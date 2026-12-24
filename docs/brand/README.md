# R·ALLY brand assets

The slim runner-R system with the motion-sweep app icon is the active production identity. Older amber, corner, aura, wide runner-R, and chevron files in this folder are historical explorations and must not be used in new product surfaces.

## Canonical masters

| File | Use |
|---|---|
| `rally-app-icon-runner-r.png` | Opaque 1024×1024 iOS and website app icon |
| `rally-wordmark-runner-r.png` | Transparent horizontal R·ALLY wordmark |
| `rally-symbol-runner-r.png` | Transparent standalone runner-R symbol |
| `rally-oauth-logo-1024.png` | OAuth provider branding master |
| `rally-oauth-logo-120.png` | OAuth provider 120×120 upload |

The app icon must stay opaque and full bleed; do not bake rounded corners into it. Apple applies the platform mask. The transparent wordmark must be rendered without a container or baked background. Product UI should use the centralized light-surface inversion so the letter faces and runner retain contrast in both light and dark appearances.

When the identity changes, update the canonical files first, then derive the copies in the iOS asset catalog and `website/assets/`. External OAuth, Firebase, Strava, App Store Connect, analytics, and social profiles must be updated manually after repository assets ship.
