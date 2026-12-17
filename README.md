# Agent Browser

A [Zeron](https://github.com/zeronsh/zeron) plugin that lets agents in Zeron chats use Zeron's own browser.

Zeron gives every plugin's pages a browser profile of their own, never the browser panel's, so sign-ins
from the panel don't carry over. Sign in once inside the plugin: run **Show or hide the agent browser**
from Zeron's menu bar (`agent-browser/toggle`), sign in in the view that opens under the sidebar, then hide it.

## Tools

| tool | does |
|---|---|
| `browser_open` | open a URL and wait for it to load |
| `browser_read` | the page's url, title, visible text, and a numbered list of links, buttons and fields |
| `browser_click` | click an element by its number from `browser_read`, or by CSS selector |
| `browser_type` | type into a field (React-safe), optionally submitting |
| `browser_eval` | run a JavaScript expression in the page and return its result |

Agents see them as `agent_browser__browser_open` and so on.

## How it works

Zeron's browser is a WebKitGTK web view, not Chromium, so there is no DevTools port to attach to. The plugin
opens one page with `ui.web` and drives it with `:load` and `:eval`. WebKit runs a page only while it is
attached to the window, so the plugin keeps it in a 1 pt view under the sidebar. A load waits for the new
document to be readable (it marks the old window first), at most 20 s, because Zeron ends a tool call at 30 s.

## Limits

- Clicks and typing are DOM events from JavaScript, not real input: sites that check for trusted events
  (Google's own sign-in among them) may ignore them. Sign in by hand in Zeron's browser panel.
- One shared page for all agents; two chats driving it at once will collide.
- Works only while the Zeron app is open, with the sidebar shown.

## Install

Copy this folder to `~/.zeron/plugins/agent-browser` (or install a `.zeron-plugin` export from Settings → Plugins),
then allow its permissions: `web`, `tools`, `ui.add`.

`zeron.luau` is Zeron's plugin SDK, copied in by Zeron (MIT).
