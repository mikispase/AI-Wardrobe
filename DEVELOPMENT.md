# AI Wardrobe development backlog

See [ARCHITECTURE.md](ARCHITECTURE.md) for the technologies, project structure, and implementation guidelines.

## SwiftUI ViewModels

- Keep `View` types declarative. Use `body`, computed view properties, and small subviews for presentation.
- Put action handlers, filtering, validation, asynchronous workflows, and persistence coordination in ViewModels or the relevant domain service. A view can bind to state, forward a user action, and present or dismiss a system UI element.
- Keep framework-required methods on adapters such as `UIViewControllerRepresentable` and its coordinators.

## Export and import wardrobe

**Status:** Implemented. AirDrop export and import confirmed on the user's devices.

Let users move their wardrobe to another iPhone with a single export file.

- **Export Wardrobe** packages clothing details, original photos, background-free cutouts, favorites, saved outfits, and calendar history in one `.aiwardrobe` file.
- Users can transfer the file through AirDrop or Files and select it with **Import Wardrobe** on the new iPhone.
- The app previews the archive before importing records into SwiftData, copying photos into local storage, and reconnecting saved outfits to their clothing. Repeated imports keep existing records.
- Verify that names, categories, photos, cutouts, favorites, and outfit contents survive a transfer to a second installation.
## Wardrobe Chat translation

Open `AI Wardrobe.xcodeproj`. Xcode resolves the community ML Kit Swift package
and links its `MLKitTranslate` product. Update the bundled translation resources
from the same package release when changing the package version.

Wardrobe Chat uses Google Translate through ML Kit for on-device translation.
The first request for a language may need a model download over Wi-Fi.
[Google ML Kit Translation](https://developers.google.com/ml-kit/language/translation)
