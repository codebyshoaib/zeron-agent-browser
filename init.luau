local zeron = require("./zeron")("agent-browser")

-- Agent Browser: tools that let agents drive one page in Zeron's own (WebKit) browser.
-- Zeron gives a plugin's pages a profile of their own (web-profiles/plugin_agent-browser_<name>),
-- never the browser panel's, so the person signs in once here (the "Show or hide" command).

local web: any = nil
local function page(): any
	if not web then
		-- A page outlives the plugin's reloads (it's found by id); start this run with a fresh one.
		pcall(function()
			ui.web("agent-browser-page"):close()
		end)
		web = ui.web("agent-browser-page", { profile = "agent" })
	end
	return web
end

-- WebKit only loads and runs a page that is attached to the window, so keep it attached
-- under the sidebar, 1 pt tall. shortcut: hidden with the sidebar; move to a panel tab if that bites.
-- The menu command shows it full height so the person can sign in or watch (plugins get a profile of their own).
local shown = ui.state("agent_browser_shown", false)

ui.command({
	id = "toggle",
	title = "Show or hide the agent browser",
	run = function()
		shown:set(not shown:peek())
	end,
})

zeron.place({
	at = "#sidebar",
	after = function(): Node
		local big = shown:get()
		return ui.webview({
			id = "agent-browser-view",
			label = "Agent browser page",
			web = page(),
			w_full = true,
			h = if big then 520 else 1,
		})
	end,
})

local function sleep(seconds: number)
	ui.sleep(seconds * 1000):await() -- ui.sleep counts milliseconds (zeron.sleep, in services, counts seconds)
end

local eval: (js: string, limit: number?) -> any

-- Waits until the page has loaded, up to `limit` seconds (default 20: Zeron gives a tool call 30).
-- web.loading can stay true long after the document is complete (slow images, trackers), so the
-- document's own readyState counts too.
-- Call mark() before an action: a page that loads after it is a new window without the mark.
local function mark()
	pcall(eval, "window.__agentOld = true", 2)
end

local function settle(limit: number?)
	local w = page()
	local waited = 0
	while waited < (limit or 20) do
		sleep(0.25)
		waited += 0.25
		local ok, r = pcall(eval, "(window.__agentOld ? 'old ' : 'new ') + document.readyState", 2)
		-- "interactive": the new document is parsed and readable; images may still be coming.
		if ok and (r == "new complete" or r == "new interactive") then
			return
		end
		-- Nothing navigated (a click that only changed the page): done once Zeron says so.
		if ok and type(r) == "string" and string.sub(r, 1, 3) == "old" and w.loading ~= true and waited >= 1 then
			return
		end
	end
end

-- web:eval takes a callback; turn it into a value this task can wait for.
function eval(js: string, limit: number?): any
	local done, value, err = false, nil, nil
	page():eval(js, function(v: any, e: string?)
		value, err, done = v, e, true
	end)
	local waited = 0
	while not done and waited < (limit or 15) do
		sleep(0.05)
		waited += 0.05
	end
	if not done then
		error("the page did not answer in time")
	end
	if err then
		error(err)
	end
	return value
end

local function js_string(s: string): string
	s = string.gsub(s, "\\", "\\\\")
	s = string.gsub(s, '"', '\\"')
	s = string.gsub(s, "\n", "\\n")
	s = string.gsub(s, "\r", "\\r")
	s = string.gsub(s, "\u{2028}", "\\u2028")
	s = string.gsub(s, "\u{2029}", "\\u2029")
	return `"{s}"`
end

local function state(): { url: string?, title: string?, loading: boolean }
	local w = page()
	return { url = w.url, title = w.title, loading = w.loading == true }
end

local function need_page()
	local u = page().url
	if type(u) ~= "string" or u == "" then
		error("no page is open: call browser_open first")
	end
end

-- Finds the element an agent names: data-agent-ref from browser_read, or a CSS selector.
local function target_js(args: any): string
	if type(args.ref) == "number" then
		return `document.querySelector('[data-agent-ref="{math.floor(args.ref)}"]')`
	elseif type(args.selector) == "string" and args.selector ~= "" then
		return `document.querySelector({js_string(args.selector)})`
	end
	error("give ref (from browser_read) or selector")
end

zeron.tool({
	name = "browser_open",
	run = function(args: any)
		local url = args.url
		if type(url) ~= "string" or not (string.match(url, "^https?://")) then
			error("url must start with http:// or https://")
		end
		mark()
		if page().loading == true then
			page():stop() -- a load stuck on a slow request blocks the next one
		end
		page():load(url)
		settle()
		local s = state()
		local w = page()
		if w.error then
			error(`could not load {url}: {tostring(w.error)}`)
		end
		return s
	end,
})

local READ_JS = [[
(function (sel, max) {
  var root = sel ? document.querySelector(sel) : document.body;
  if (!root) return JSON.stringify({ error: "no element matches " + sel });
  var text = (root.innerText || "").replace(/\n{3,}/g, "\n\n").trim();
  var cut = text.length > max;
  if (cut) text = text.slice(0, max);
  document.querySelectorAll("[data-agent-ref]").forEach(function (e) { e.removeAttribute("data-agent-ref"); });
  var q = 'a[href], button, input:not([type=hidden]), textarea, select, [role=button], [role=link], [role=textbox], [role=checkbox], [role=menuitem], [role=tab], [contenteditable=""], [contenteditable=true]';
  var items = [], n = 0;
  root.querySelectorAll(q).forEach(function (e) {
    var r = e.getBoundingClientRect();
    if (r.width === 0 && r.height === 0) return;
    var st = getComputedStyle(e);
    if (st.visibility === "hidden" || st.display === "none") return;
    n += 1;
    e.setAttribute("data-agent-ref", String(n));
    var tag = e.tagName.toLowerCase();
    var role = e.getAttribute("role") || (tag === "a" ? "link" : tag === "input" ? "input:" + (e.type || "text") : tag);
    var label = (e.getAttribute("aria-label") || e.innerText || e.value || e.placeholder || e.title || e.name || "").replace(/\s+/g, " ").trim().slice(0, 80);
    var extra = tag === "a" ? " -> " + (e.getAttribute("href") || "").slice(0, 120) : "";
    if (n <= 300) items.push("[" + n + "] " + role + " \"" + label + "\"" + extra);
  });
  if (n > 300) items.push("... and " + (n - 300) + " more (narrow with selector)");
  return JSON.stringify({ url: location.href, title: document.title, text: text, truncated: cut, elements: items.join("\n") });
})
]]

zeron.tool({
	name = "browser_read",
	run = function(args: any)
		need_page()
		local sel = if type(args.selector) == "string" and args.selector ~= "" then js_string(args.selector) else "null"
		local max = if type(args.max_chars) == "number" then math.max(500, math.floor(args.max_chars)) else 20000
		-- The page answers with a JSON string: return it as is, agents read JSON.
		return eval(`{READ_JS}({sel}, {max})`)
	end,
})

zeron.tool({
	name = "browser_click",
	run = function(args: any)
		need_page()
		mark()
		local found = eval(`(function () \{ var e = {target_js(args)}; if (!e) return "missing"; e.scrollIntoView(\{block: "center"}); e.click(); return "ok"; })()`)
		if found ~= "ok" then
			error("no such element: call browser_read again, the page may have changed")
		end
		settle(20)
		return state()
	end,
})

-- Sets the value through the native setter so React/Vue inputs see the change.
local TYPE_JS = [[
(function (e, text, submit) {
  if (!e) return "missing";
  e.scrollIntoView({block: "center"}); e.focus();
  if (e.isContentEditable) { e.textContent = text; }
  else {
    var proto = e.tagName === "TEXTAREA" ? HTMLTextAreaElement.prototype : e.tagName === "SELECT" ? HTMLSelectElement.prototype : HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, "value").set.call(e, text);
  }
  e.dispatchEvent(new Event("input", {bubbles: true}));
  e.dispatchEvent(new Event("change", {bubbles: true}));
  if (submit) {
    var o = {key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true};
    var go = e.dispatchEvent(new KeyboardEvent("keydown", o));
    e.dispatchEvent(new KeyboardEvent("keyup", o));
    if (go && e.form) { if (e.form.requestSubmit) e.form.requestSubmit(); else e.form.submit(); }
  }
  return "ok";
})
]]

zeron.tool({
	name = "browser_type",
	run = function(args: any)
		need_page()
		if type(args.text) ~= "string" then
			error("text is required")
		end
		local submit = if args.submit == true then "true" else "false"
		mark()
		local js = TYPE_JS .."(" .. target_js(args) .. ", " .. js_string(args.text) .. ", " .. submit .. ")"
		if eval(js) ~= "ok" then
			error("no such element: call browser_read again, the page may have changed")
		end
		if args.submit == true then
			settle(20)
		end
		return state()
	end,
})

zeron.tool({
	name = "browser_eval",
	run = function(args: any)
		need_page()
		if type(args.js) ~= "string" or args.js == "" then
			error("js is required")
		end
		local js = `(function () \{ var v = ({args.js}); if (v === undefined) return "undefined"; if (typeof v === "string") return v; try \{ return JSON.stringify(v); } catch (e) \{ return String(v); } })()`
		mark()
		local value = eval(js, 15)
		settle(10)
		return { result = value, page = state() }
	end,
})
