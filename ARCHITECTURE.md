# AI Wardrobe architecture

AI Wardrobe is a native iPhone and iPad app. The minimum deployment target is iOS 27.0. Clothing, saved outfits, and wear history live in an on-device SwiftData store. Clothing recognition and outfit generation run through Apple's on-device Foundation Models.

## Technologies and responsibilities

| Use | Technology |
| --- | --- |
| Screens, navigation, sheets, and adaptive layouts | Swift and SwiftUI |
| Clothing, outfit relationships, and calendar history | SwiftData |
| Form and generation state | Swift Observation with `@Observable` where a view model owns the workflow |
| Photo selection and capture | PhotosUI and the native camera picker |
| Background removal and image processing | Vision and ImageIO |
| Clothing recognition and outfit suggestions | Foundation Models with separate `@Generable` response types |
| Photo processing, AI, weather, and transfer operations | Swift Concurrency with async/await and cancellation |
| Optional local weather | Core Location, OpenWeather, and Keychain for the user's API key |
| Backup and transfer | Versioned `.aiwardrobe` files, the system share sheet, and the Files document picker |

## Project structure

- `App/` creates the SwiftData container, connects concrete dependencies, and owns app-level tab and sheet navigation.
- `Core/Models/` contains SwiftData models and display labels. `Core/Repositories/` owns writes, lookups, and persistence for clothing, outfits, wear history, and transfers.
- `Core/Services/` handles imaging, Foundation Models, weather, and archive file I/O. Services that a feature needs to substitute in tests use protocols.
- `Core/Components/` contains reusable UI such as clothing images. `Features/` groups screens and feature-specific logic by user workflow.
- `AI WardrobeTests/` uses Swift Testing for business logic and persistence. `AI WardrobeUITests/` uses XCUIAutomation for navigation and interactions.

## Key data flows

- **Add clothing.** Normalize the photo, try Vision background removal, and optionally suggest metadata with Foundation Models. The user reviews before saving. Store the original and any cutout in local file storage and save relative paths in SwiftData. App previews display the cutout when available.
- **Generate outfits.** The generator view model reads wardrobe metadata and, when enabled, recent wear history through injected dependencies. `OutfitRules` filters candidates and validates suggested IDs, clothing slots, and preferences. Only validated local items are displayed or saved. Manual outfit creation and editing use the outfit repository directly.
- **Wear history.** Calendar entries store the original local calendar day and a snapshot of the outfit name and clothing IDs. Editing or deleting a saved outfit leaves the historical entry intact.
- **Weather.** Request location only when the user asks for current weather. Send rounded coordinates to OpenWeather and keep the API key in device Keychain. Manual weather and season selection are available when the lookup is unavailable.
- **Transfer.** Preview the archive before import. Restore image files, commit records and relationships, and clean up staged files on failure. Use stable identifiers to skip existing records on repeated imports. The archive contains wardrobe data and history. The API key stays in Keychain.

## Rules for future changes

- Keep SwiftUI presentation in the feature views and reusable decisions in feature rules, view models, services, or repositories. Inject dependencies at the app entry point or feature initializer and use mocks to test behavior without Apple Intelligence.
- Keep wardrobe data local. Document any new network request and its data before adding it.
- Preserve existing SwiftData records, stable IDs, and relative file paths when changing the schema or backup format. Test opening the previous store and importing a previous-format backup when relevant.
- Build in Xcode against the iOS 27.0 deployment target. Run relevant tests and verify camera, live Apple Intelligence, and cross-device handoffs on supported hardware when those flows change.
