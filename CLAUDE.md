# Claude Edge

Touch dashboard for Claude Code: one Node server (`server.js`) and one page (`public/index.html`). The README covers features and setup; this file covers working on it.

## Rules

- **Zero dependencies.** Node 18+ built-ins and plain HTML/JS only. No npm packages, no build step for the page.
- **This is a public repo.** Never commit tokens, IPs, hostnames or anything from `~/.claude-edge/`. `icue-widget/dist/` holds a built widget with the user's token in it and stays ignored.
- **Approvals are a security boundary.** Keep the behavior the README's Security section promises: token on every API call, foreign `Origin`/`Host` rejected, "Always" saves only the rule Claude Code suggested, press-and-hold for risky commands, machine tokens can send events but never approve.
- **Hooks must fail fast.** If the server is down or slow, Claude Code has to carry on as normal. Don't add anything that makes a hook wait, except the `PermissionRequest` hold.
- Keep the README in step with any change to behavior, setup or security.

## Testing

- Syntax: `node --check server.js` (and any other `.js` you touched).
- UI: `npm run demo` serves made-up sessions and approvals on the next port up (47822), with no hooks or disk access. Use it instead of the live server on 47821, which the user's real sessions depend on.
- Check layout at the iCUE widget sizes the user uses: L (1688×696) and XL (2536×696). S/M compact layouts exist but aren't a priority.
- Real approve/deny tapped from the widget has never been tested end to end. Say so rather than assume it works.

## The live install (user's PC)

- A "Claude Edge" background task (no window, starts at boot) runs `run-edge.ps1`, which restarts the server whenever it exits and logs to `~/.claude-edge/server.log`.
- The iCUE widget frames the live server and reloads when `public/index.html` changes, so page changes need no re-import. Server changes need a restart.
- To restart, run `.\start-edge.ps1 -Restart -NoBrowser`. The server runs in session 0, so a normal shell can't see its command line or stop it, and stopping the task alone leaves the server running.
