<!-- Linked from doc/README.md. Keeping passwords out of reports. -->

# Secret masking

Reports and exports replace registered secret values with `***`. That covers
JSON and JUnit clipboard reports, the failure report, Cucumber NDJSON (curl
attachments, app logs, and error messages), step-by-step guides, the batch
status JSON, and host file exports. URL-encoded and base64 forms of the same value are replaced too.

## Register a value

```dart
FannySecrets.register(Platform.environment['FANNY_PASSWORD']!);
FannySecrets.registerAll([apiToken, refreshToken]);
```

Values shorter than four characters are ignored, so a tiny string cannot
punch holes through a base64 screenshot.

## Password-like extract names

When a step extracts a value whose name looks like a secret (`password`,
`token`, `secret`, `apiKey`, …), Fanny registers it automatically:

```json
{
  "id": "ask_password",
  "action": "ui.ask",
  "params": { "message": "Password?" },
  "extract": { "password": "value" }
}
```

Recording already writes `"$vars.password"` for `obscureText` fields — see
[Record a flow](recording.md#password-fields). Seed that var, and the typed
characters never appear in a report.

## Clear between tests

```dart
tearDown(FannySecrets.clear);
```
