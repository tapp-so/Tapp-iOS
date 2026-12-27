# Tapp iOS SDK

> Official iOS package for integrating **Tapp** attribution & referral tracking into your app.

<p align="center">
  <a href="https://github.com/tapp-so/Tapp-iOS"><img alt="GitHub stars" src="https://img.shields.io/github/stars/tapp-so/Tapp-iOS?style=social"></a>
  <a href="https://github.com/tapp-so/Tapp-iOS/releases"><img alt="GitHub release" src="https://img.shields.io/github/v/release/tapp-so/Tapp-iOS"></a>
  <a href="https://github.com/tapp-so/Tapp-iOS/blob/main/LICENSE.md"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-green.svg"></a>
</p>

## Overview

**Tapp iOS SDK** provides the client-side building blocks for **mobile app attribution** and **affiliate/referral tracking**. Use it to:

* Track installs and sessions
* Attribute conversions to campaigns, partners, and referral sources
* Handle referral links and deep links
* Record custom events with metadata

This repository contains the Swift package and testing targets used across Tapp-powered apps.

## Features

* ✅ Swift Package with CocoaPods spec
* 🔗 Deep link & universal link handling helpers
* 🧭 Install/session lifecycle tracking primitives
* 🧮 Lightweight analytics event API
* 🔧 Sandbox and production environments, configured in code

## Requirements

* **Xcode**: 16+
* **Swift**: the package declares `swift-tools-version: 5.7`
* **Platforms**: iOS 15+. Check `Package.swift` for the authoritative minimums.

> If you need older platform support, open an issue with your target versions and use case.

## Installation

### Swift Package Manager

Add **Tapp-iOS** directly from GitHub:

1. In Xcode, go to **File → Add Packages…**

2. Enter the repository URL:

   ```text
   https://github.com/tapp-so/Tapp-iOS.git
   ```

3. Choose the latest version tag (see [tags](https://github.com/tapp-so/Tapp-iOS/tags)).

4. Add the **Tapp** product to your app target.

Or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/tapp-so/Tapp-iOS.git", from: "1.1.26")
]
```

### CocoaPods

Swift Package Manager is the primary install path; CocoaPods is also supported. CocoaPods releases after 1.1.24 are published only to [tapp-so/Specs](https://github.com/tapp-so/Specs).

Add both source lines at the top of your `Podfile`, in this order, then the pod:

```ruby
source 'https://github.com/tapp-so/Specs.git'   # must come first
source 'https://cdn.cocoapods.org/'

pod 'Tapp'
```

Both source lines are required, in this order. Once a Podfile declares any source, CocoaPods stops adding trunk automatically, so the CDN line is needed for other pods.

## Quick Start

1. **Import and configure** in your `AppDelegate`. Start the SDK once for the whole app; do not start it from a `SceneDelegate`, which can run once per window:

```swift
import Tapp

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {

        let configuration = TappConfiguration(authToken: "<TAPP_AUTH_TOKEN>",
                                              env: .sandbox,
                                              tappToken: "<TAPP_TOKEN>",
                                              affiliate: .tapp)
        Tapp.start(config: configuration,
                   delegate: self)
        return true
    }
}
```

> The exact API surface may evolve; see inline docs and source for available calls.

## Generating links

1. At any point you can call the Tapp SDK to generate a unique link:

```swift
let request = AffiliateURLConfiguration(influencer: influencer, adgroup: adgroup, creative: creative, data: data)

Tapp.url(config: request) { result in
    DispatchQueue.main.async {
        switch result {
        case .success(let response):
            completion?(Result.success(response.url))
        case .failure(let error):
            completion?(Result.failure(error))
        }
    }
}
```

An `async` form is also available: `let response = try await Tapp.url(config: request)`.

> The exact API surface may evolve; see inline docs and source for available calls.

## Deferred Links

Conform to TappDelegate in order to receive information as soon as the app gets installed about the deferred link, if it exists.

```swift
extension AppDelegate: TappDelegate {
    func didOpenApplication(with data: TappDeferredLinkData) {
        //Process the deferred link data from where this installation originated.
        //data.tappURL (URL)
        //data.attributedTappURL (URL)
        //data.influencer (String)
        //data.data ([String: String]?)
        //data.isFirstSession (Bool)
    }

    func didFailResolvingURL(url: URL, error: Error) {
        //Handle the error
    }

    func didFailInitialization(error: Error) {
        //Tapp.start(config:delegate:) returns before the SDK has reached Tapp.
        //This is called if that start-up fails, for example when the tokens are
        //rejected or the environment does not match the Tapp account.
        //error.localizedDescription says why.
    }
}
```

All three delegate methods are optional.

## Deep Links

Forward open URL / user activity to Tapp so referrals can be attributed correctly on deep links.

**Scene-based apps:**

Universal links arrive as a user activity; read the URL from `userActivity.webpageURL`.

When the app is already running (foreground or background):

```swift
func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    if let url = userActivity.webpageURL, Tapp.shouldProcess(url: url) {
        Tapp.fetchLinkData(for: url) { result in
            switch result {
            case .success(let linkData):
                //Process the link data
                break
            case .failure(let error):
                //Handle error
                break
            }
        }
    }
}
```

When the link launches the app (cold start), `scene(_:continue:)` is not called. The user activity is delivered in the connection options instead:

```swift
func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    if let userActivity = connectionOptions.userActivities.first(where: { $0.activityType == NSUserActivityTypeBrowsingWeb }),
       let url = userActivity.webpageURL, Tapp.shouldProcess(url: url) {
        Tapp.fetchLinkData(for: url) { result in
            switch result {
            case .success(let linkData):
                //Process the link data
                break
            case .failure(let error):
                //Handle error
                break
            }
        }
    }
}
```

If your app also opens Tapp links through a custom URL scheme:

```swift
func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let tappContexts = URLContexts.filter { Tapp.shouldProcess(url: $0.url) }
    tappContexts.forEach { context in
        Tapp.fetchLinkData(for: context.url) { result in
            switch result {
            case .success(let linkData):
                //Process the link data
                break
            case .failure(let error):
                //Handle error
                break
            }
        }
    }
}
```

On a cold start, custom-scheme URLs are delivered in `connectionOptions.urlContexts` in `scene(_:willConnectTo:options:)`; handle them the same way.

**AppDelegate-based apps:**

```swift
func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey : Any] = [:]) -> Bool {
    if Tapp.shouldProcess(url: url) {
        Tapp.fetchLinkData(for: url) { result in
            switch result {
            case .success(let linkData):
                //Process the link data
                break
            case .failure(let error):
                //Handle error
                break
            }
        }
    }

    return true
}

func application(_ application: UIApplication, continue userActivity: NSUserActivity,
                 restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void) -> Bool {
    if let url = userActivity.webpageURL, Tapp.shouldProcess(url: url) {
        Tapp.fetchLinkData(for: url) { result in
            switch result {
            case .success(let linkData):
                //Process the link data
                break
            case .failure(let error):
                //Handle error
                break
            }
        }
    }
    return true
}
```

`Tapp.fetchLinkData(for:)` also has an `async` form: `let linkData = try await Tapp.fetchLinkData(for: url)`.

You would need to add the Associated Domains capability in Xcode in your target settings (Under Signing & capabilities) and add the following applinks values:

<img width="617" height="137" alt="Screenshot 2026-03-26 at 15 03 58" src="https://github.com/user-attachments/assets/31f9b9b4-23f5-4445-91d2-2be90a72cb2c" />

Use the `applinks:` value for your app's Tapp link domain, as shown in your Tapp dashboard.

> [!IMPORTANT]
> Your provisioning profile(s) must include the Associated Domains entitlement. If it is not enabled yet, generate a new profile from your Apple developer account.

## Retrieving origin link data

At any point in the app's lifecycle you can retrieve the referrer's link data (if any)

```swift

Tapp.fetchOriginLinkData { result in
    switch result {
    case .success(let linkData):
        break
    case .failure(let error):
        break
    }
}
```

## Attribution & Events

Use a simple, flexible event API to record user actions and revenue.

```swift

//Register a predefined Tapp event. We provide a comprehensive list of the most app-related events.

let metadata: [String: Encodable] = ["key1": "value1", "key2": 100] // Optional
Tapp.handleTappEvent(event: TappEvent(eventAction: .completeRegistration, metadata: metadata))

//Register a custom Tapp event.

let name: String = "event name"
let eventAction = EventAction.custom(name)
let customMetadata: [String: Encodable] = ["key1": "value1", "key2": 100] // Optional
Tapp.handleTappEvent(event: TappEvent(eventAction: eventAction, metadata: customMetadata))

```

`Tapp.handleEvent(config:)` is a different call: it sends an event to a third-party measurement SDK (for example through [Tapp-Adjust-iOS](https://github.com/tapp-so/Tapp-Adjust-iOS)) and does nothing with `affiliate: .tapp`. Use `handleTappEvent` for Tapp events.

## Versioning

We follow semantic versioning. See [Releases](https://github.com/tapp-so/Tapp-iOS/releases) for notes and pinned tags.

## License

MIT © TAPP.SO LIMITED — see [LICENSE.md](LICENSE.md).
