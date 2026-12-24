# Third-party notices

KeyTab vendors its build dependencies so a release tag contains the source actually used to build the app.

## Sparkle 2.11.1

- Project: <https://github.com/sparkle-project/Sparkle>
- Local source: `vendor/Sparkle`
- License: MIT, BSD, and component-specific permissive notices
- Exact upstream license and included component notices: `resources/licenses/Sparkle-LICENSE.txt`

## ShortcutRecorder

- Project: <https://github.com/Kentzo/ShortcutRecorder>
- Fork used by upstream AltTab: <https://github.com/lwouis/ShortcutRecorder>
- Local source: `vendor/ShortcutRecorder`
- Copyright: ShortcutRecorder Contributors, as identified in the vendored source headers
- License: Creative Commons Attribution 4.0 International
- Exact upstream license: `resources/licenses/ShortcutRecorder-LICENSE.txt`
- Modified by KeyTab: `Package.swift` lowers `swift-tools-version` from 5.9 to 5.8. All other files match the copy vendored by AltTab v11.11.0 (source recorded in `vendor/ShortcutRecorder/UPSTREAM`).

No AppCenter SDK, analytics SDK, telemetry client, license service, or bundled Apple font is included in KeyTab.
