# Soustřel

Střelecký deník: a shooting diary for iPhone and iPad, in Czech: sessions and drills with shots tapped on the target, guns and their cleaning, ammunition stock, costs and statistics. It imports and exports the Excel workbook "Střelecký deník".

The app starts empty. Everything stays on the phone; nothing is sent anywhere.

- `Core/`: the calculations, the Excel files and the backup, in plain Swift. `swift test` runs their tests, on Linux too.
- `App/`: the screens in SwiftUI.
- `project.yml`: the Xcode project, made by XcodeGen in GitHub Actions. Merging to `main` uploads a build to TestFlight once the secrets `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8` exist.

Never commit a real diary: this repository is public. Tests use made-up data. To check a real workbook on your own computer, run `DIARY=/path/file.xlsx swift test`.

The typeface is [Barlow](https://github.com/jpt/barlow), under the SIL Open Font License (`App/Fonts/OFL.txt`).
