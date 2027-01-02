# Archive

Kept for reference. Nothing here is built, checked, shipped or kept up to date.

- `MyUI_Test/`: the in-game test suites, screenshot harness and layout probe (`/myuitest`,
  `/myuiprobe`). Its suites describe MyUI's early phases. Archived 2027-01-02.
- `tools/`, `shots/`, `test/`: the scripts that filed, compared and approved its screenshots,
  the approved screenshots, and the offline tests for both.

To bring it back, revert the commit that archived it: that also restores its zip, checks and
places in the docs. MyUI still has the two hooks it uses (`MyUI_TestAPI` in `Core.lua`,
`cursorSuspended` in `Reveal.lua`).
