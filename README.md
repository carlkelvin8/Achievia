# achievia

A new Flutter project.

## Automated emulator smoke test

With a signed-out Android emulator running, execute:

```powershell
.\scripts\test_emulator.ps1
```

Pass `-DeviceId emulator-5556` to target another device, or
`-IncludeUnitTests` to run the existing unit/widget suite first.
The smoke test launches the real app and checks empty/invalid login validation,
password visibility, registration navigation, and password-reset navigation and
required-email validation. It does not submit valid credentials, create accounts,
or send reset emails. An existing signed-in session fails the launch assertion
without signing it out.

The equivalent Flutter command is:

```powershell
flutter test integration_test/auth_smoke_test.dart -d emulator-5554 --reporter expanded
```

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
