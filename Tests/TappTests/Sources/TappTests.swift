import Testing
import XCTest
import TappNetworking
@testable import Tapp

final class TappTests: XCTestCase {
    var dependenciesHelper: DependenciesHelper!
    var sut: Tapp!
    var tappDelegate: TappDelegateMock!
    override func setUp() {
        dependenciesHelper = .init()
        tappDelegate = .init()
        sut = Tapp(dependencies: dependenciesHelper.dependencies)
        super.setUp()
    }

    override func tearDown() {
        dependenciesHelper = nil
        super.tearDown()
    }

    func testStartWithoutStoredConfig() {
        XCTAssertNil(dependenciesHelper.keychainHelper.config)

        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()

        sut.start(config: config, delegate: tappDelegate)

        XCTAssertEqual(dependenciesHelper.keychainHelper.setBundleID, "bundleID123")
        XCTAssertEqual(dependenciesHelper.keychainHelper.setEnvironment, .sandbox)
        XCTAssertNotNil(dependenciesHelper.keychainHelper.config)
        XCTAssertEqual(dependenciesHelper.keychainHelper.saveCalledCount, 1)

        XCTAssertTrue(dependenciesHelper.tappAffiliateService.secretsCalled)
    }

    func testStartWithStoredConfig() {
        dependenciesHelper.keychainHelper.configObject = config

        sut.start(config: config, delegate: tappDelegate)

        XCTAssertEqual(dependenciesHelper.keychainHelper.setBundleID, "bundleID123")
        XCTAssertEqual(dependenciesHelper.keychainHelper.setEnvironment, .sandbox)
        XCTAssertEqual(dependenciesHelper.keychainHelper.saveCalledCount, 0)
    }

    // (a) Stored .tapp + incoming .adjust with the same tokens must switch to the Adjust service.
    func testStartWithStoredTappAffiliateAndIncomingAdjustResolvesOverrideService() {
        let queue = DispatchQueue(label: "testStartAffiliateChange")
        let overrideSut = TappWithOverrideServiceMock(dependencies: dependenciesHelper.dependencies, dispatchQueue: queue)

        let storedConfig = config
        storedConfig.set(deviceID: "device123")
        storedConfig.set(appToken: "oldTappSecret")
        storedConfig.set(hasProcessedReferralEngine: true)
        dependenciesHelper.keychainHelper.configObject = storedConfig
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "adjustSecret", brandedURL: URL(string: "https://tapp.so")!)

        let incomingConfig = TappConfiguration(authToken: "authToken123",
                                               env: .sandbox,
                                               tappToken: "tappToken123",
                                               affiliate: .adjust,
                                               bundleID: "bundleID123")

        // Hold the engine queue so the synchronous part of start(config:) can be inspected first.
        queue.suspend()
        overrideSut.start(config: incomingConfig, delegate: tappDelegate)

        XCTAssertEqual(dependenciesHelper.keychainHelper.saveCalledCount, 1)
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.affiliate, .adjust)
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.deviceID, "device123", "install identity survives an affiliate change")
        XCTAssertNil(dependenciesHelper.keychainHelper.config?.appToken, "old affiliate secret is dropped")
        XCTAssertFalse(dependenciesHelper.keychainHelper.config!.hasProcessedReferralEngine)
        XCTAssertTrue(overrideSut.affiliateService === overrideSut.overrideServiceMock)

        queue.resume()
        queue.sync {}

        XCTAssertEqual(dependenciesHelper.tappAffiliateService.secretsAffiliate, .adjust)
        XCTAssertTrue(overrideSut.overrideServiceMock.initializeCalled)
        XCTAssertFalse(dependenciesHelper.tappAffiliateService.initializeCalled)
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.appToken, "adjustSecret")
    }

    // (b) An identical config (different instance) must not be re-saved.
    func testStartWithUnchangedConfigDoesNotResave() {
        let storedConfig = config
        storedConfig.set(deviceID: "device123")
        dependenciesHelper.keychainHelper.configObject = storedConfig

        sut.start(config: config, delegate: tappDelegate)

        XCTAssertEqual(dependenciesHelper.keychainHelper.saveCalledCount, 0)
        XCTAssertTrue(dependenciesHelper.keychainHelper.config === storedConfig)
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.deviceID, "device123")
        XCTAssertTrue(sut.affiliateService === dependenciesHelper.tappAffiliateService)
    }

    // (c) A token change still replaces the stored config outright, as before.
    func testStartWithChangedTokensResaves() {
        let storedConfig = config
        storedConfig.set(deviceID: "device123")
        dependenciesHelper.keychainHelper.configObject = storedConfig

        let incomingConfig = TappConfiguration(authToken: "newAuthToken",
                                               env: .sandbox,
                                               tappToken: "newTappToken",
                                               affiliate: .tapp,
                                               bundleID: "bundleID123")

        sut.start(config: incomingConfig, delegate: tappDelegate)

        XCTAssertEqual(dependenciesHelper.keychainHelper.saveCalledCount, 1)
        XCTAssertTrue(dependenciesHelper.keychainHelper.config === incomingConfig)
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.authToken, "newAuthToken")
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.tappToken, "newTappToken")
        XCTAssertNil(dependenciesHelper.keychainHelper.config?.deviceID)
    }

    func testInitializeEngineWithMissingConfiguration() {
        sut.initializeEngine { result in
            switch result {
            case .success:
                XCTFail()
            case .failure(let error):
                guard let tappError = error as? TappError else {
                    XCTFail()
                    return
                }
                switch tappError {
                case .missingConfiguration:
                    break
                default:
                    XCTFail()
                }
            }
        }
    }

    func testInitializeEngine() {
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: URL(string: "https://tapp.so")!)

        let expectation = expectation(description: "testInitializeEngine")
        sut.initializeEngine { _ in
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertTrue(dependenciesHelper.tappAffiliateService.secretsCalled)
    }

    func testURL() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: url)
        dependenciesHelper.tappAffiliateService.urlResponse = GeneratedURLResponse(url: url)
        let expectation = expectation(description: "testInitializeEngine")
        let configuration = AffiliateURLConfiguration(influencer: "influencer", adgroup: "adgroup", creative: "creative", data: [:])
        sut.url(config: configuration) { result in
            switch result {
            case .success(let response):
                XCTAssertEqual(response.url, url)
            case .failure:
                XCTFail()
            }
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertTrue(dependenciesHelper.tappAffiliateService.initializeCalled)
    }

    func testFetchLinkDataWhenShouldProcessFalse() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.tappAffiliateService.shouldProcessURL = false

        sut.internalFetchLinkData(for: url) { result in
            switch result {
            case .success:
                XCTFail()
            case .failure(let error):
                guard let err = error as? TappServiceError else {
                    XCTFail()
                    return
                }
                switch err {
                case .unprocessableEntity:
                    break
                default:
                    XCTFail()
                }
            }
        }
    }

    func testHandleEvent() {
        var event = TappEvent(eventAction: .custom(.empty))
        sut.handleTappEvent(event: event)
        XCTAssertEqual(dependenciesHelper.tappAffiliateService.sendTappEventCount, 0)

        event = TappEvent(eventAction: .custom("some_value"))
        sut.handleTappEvent(event: event)
        XCTAssertEqual(dependenciesHelper.tappAffiliateService.sendTappEventCount, 1)

        event = TappEvent(eventAction: .addToCart)
        sut.handleTappEvent(event: event)
        XCTAssertEqual(dependenciesHelper.tappAffiliateService.sendTappEventCount, 2)
    }

    func testFetchLinkDataWhenShouldProcessTrue() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: url)
        dependenciesHelper.tappAffiliateService.shouldProcessURL = true

        dependenciesHelper.tappAffiliateService.fetchLinkDataDTO = TappDeferredLinkDataDTO(tappURL: url,
                                                                                           attributedTappURL: url,
                                                                                           influencer: "influencer",
                                                                                           data: [:])

        let expectation = expectation(description: "testFetchLinkDataWhenShouldProcessTrue")

        sut.internalFetchLinkData(for: url) { result in
            switch result {
            case .success(let response):
                XCTAssertEqual(response.tappURL, url)
                XCTAssertEqual(response.attributedTappURL, url)
                XCTAssertEqual(response.influencer, "influencer")
                XCTAssertEqual(response.data, [:])
                
            case .failure:
                XCTFail()
            }
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertNil(dependenciesHelper.keychainHelper.config?.originURL)
    }

    func testStartFailureInformsDelegateOnMainQueue() {
        let queue = DispatchQueue(label: "testStartFailure")
        let queuedSut = Tapp(dependencies: dependenciesHelper.dependencies, dispatchQueue: queue)
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsError = HTTPStatusError(statusCode: 401, message: "Unauthenticated.")

        queuedSut.start(config: config, delegate: tappDelegate)
        queue.sync {}

        let expectation = expectation(description: "delegate informed")
        DispatchQueue.main.async { expectation.fulfill() }
        waitForExpectations(timeout: 1.0)

        XCTAssertEqual(tappDelegate.didFailInitializationCalledCount, 1)
        let description = tappDelegate.didFailInitializationError?.localizedDescription ?? ""
        XCTAssertTrue(description.contains("401"), description)
        XCTAssertTrue(description.contains("Unauthenticated."), description)
    }

    func testStartSuccessDoesNotReportFailure() {
        let queue = DispatchQueue(label: "testStartSuccess")
        let queuedSut = Tapp(dependencies: dependenciesHelper.dependencies, dispatchQueue: queue)
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: URL(string: "https://tapp.so")!)

        queuedSut.start(config: config, delegate: tappDelegate)
        queue.sync {}

        let expectation = expectation(description: "main queue drained")
        DispatchQueue.main.async { expectation.fulfill() }
        waitForExpectations(timeout: 1.0)

        XCTAssertEqual(tappDelegate.didFailInitializationCalledCount, 0)
    }

    func testInitializeEngineWithSecretsError() {
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsError = TappTestsError.secrets

        let expectation = expectation(description: "testInitializeEngineWithSecretsError")

        sut.initializeEngine { result in
            switch result {
            case .success:
                XCTFail()
            case .failure(let error):
                guard let err = error as? TappError else {
                    XCTFail()
                    return
                }
                switch err {
                case .affiliateServiceError(affiliate: let affiliate, underlyingError: let underlyingError):
                    XCTAssertEqual(affiliate, .tapp)
                    guard let tappError = underlyingError as? TappError else {
                        XCTFail()
                        return
                    }
                    switch tappError {
                    case .affiliateServiceError(affiliate: _, underlyingError: let tErr):
                        guard let tErr = tErr as? TappTestsError else {
                            XCTFail()
                            return
                        }
                        switch tErr {
                        case .secrets:
                            break
                        default:
                            XCTFail()
                        }
                    default:
                        XCTFail()
                    }
                default:
                    XCTFail()
                }
            }
            expectation.fulfill()
        }
        sut.initializeEngine(completion: nil)

        waitForExpectations(timeout: 1.0)

        XCTAssertTrue(dependenciesHelper.tappAffiliateService.secretsCalled)
        XCTAssertEqual(dependenciesHelper.tappAffiliateService.secretsCalledCount, 1)
    }

    func testSecretsSuccess() {
        let configuration = config
        dependenciesHelper.keychainHelper.configObject = configuration
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret1", brandedURL: URL(string: "https://tapp.so")!)

        _ = sut.secrets(config: configuration) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let url):
                XCTAssertEqual(self.dependenciesHelper.keychainHelper.saveCalledCount, 1)
                XCTAssertEqual(self.dependenciesHelper.keychainHelper.config?.appToken, "secret1")
                XCTAssertEqual(url?.absoluteString, "https://tapp.so")
            case .failure:
                XCTFail()
            }
        }
    }

    func testInitializeServiceWithMissingService() {
        let configuration = TappConfiguration(authToken: "authToken123",
                                              env: .sandbox,
                                              tappToken: "tappToken123",
                                              affiliate: .adjust,
                                              bundleID: "bundleID123")
        dependenciesHelper.keychainHelper.configObject = configuration
        sut.initializeAffiliateService(brandedURL: URL(string: "https://tapp.so")) { result in
            switch result {
            case .success:
                XCTFail()
            case .failure(let error):
                guard let err = error as? TappError else {
                    XCTFail()
                    return
                }
                switch err {
                case .missingParameters(details: _):
                    break
                default:
                    XCTFail()
                }
            }
        }
    }

    func testInitializeServiceWithAlreadyInitialized() {
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.isInitialized = true

        let expectation = expectation(description: "testInitializeServiceWithAlreadyInitialized")

        sut.initializeAffiliateService(brandedURL: URL(string: "https://tapp.so")) { result in
            switch result {
            case .success:
                break
            case .failure:
                XCTFail()
            }
            expectation.fulfill()
        }

        waitForExpectations(timeout: 1.0)

        XCTAssertFalse(dependenciesHelper.tappAffiliateService.initializeCalled)
    }

    func testInitializeServiceSuccess() {
        dependenciesHelper.keychainHelper.configObject = config

        let expectation = expectation(description: "testInitializeServiceSuccess")

        sut.initializeAffiliateService(brandedURL: URL(string: "https://tapp.so")) { result in
            switch result {
            case .success:
                break
            case .failure:
                break
            }
            expectation.fulfill()
        }

        waitForExpectations(timeout: 1.0)

        XCTAssertTrue(dependenciesHelper.tappAffiliateService.initializeCalled)
        XCTAssertTrue(dependenciesHelper.keychainHelper.config!.hasProcessedReferralEngine)
        XCTAssertEqual(dependenciesHelper.keychainHelper.saveCalledCount, 1)
    }

    func testHasProcessedReferralEngine() {
        XCTAssertFalse(sut.hasProcessedReferralEngine())

        dependenciesHelper.keychainHelper.configObject = config
        XCTAssertFalse(sut.hasProcessedReferralEngine())

        dependenciesHelper.keychainHelper.configObject?.set(hasProcessedReferralEngine: true)
        XCTAssertTrue(sut.hasProcessedReferralEngine())
    }

    func testShouldProcessURL() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.tappAffiliateService.shouldProcessURL = false
        XCTAssertFalse(sut.shouldProcess(url: url))

        dependenciesHelper.tappAffiliateService.shouldProcessURL = true
        XCTAssertTrue(sut.shouldProcess(url: url))
    }

    func testFetchLinkDataWithShouldProcessFalse() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.tappAffiliateService.shouldProcessURL = false

        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: url)

        let expectation = expectation(description: "testFetchLinkDataWithShouldProcessFalse")
        sut.internalFetchLinkData(for: url) { result in
            switch result {
            case .success:
                XCTFail()
            case .failure(let error):
                guard let err = error as? TappServiceError else {
                    XCTFail()
                    return
                }
                switch err {
                case .unprocessableEntity:
                    break
                default:
                    XCTFail()
                }
            }
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertFalse(dependenciesHelper.tappAffiliateService.secretsCalled)
    }

    func testFetchLinkDataWithShouldProcessTrue() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.tappAffiliateService.shouldProcessURL = true

        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: url)

        let dto = TappDeferredLinkDataDTO(tappURL: url, attributedTappURL: url, influencer: "influencer", data: nil)
        dependenciesHelper.tappAffiliateService.fetchLinkDataDTO = dto

        let expectation = expectation(description: "testFetchLinkDataWithShouldProcessTrue")
        sut.internalFetchLinkData(for: url) { result in
            switch result {
            case .success:
                break
            case .failure:
                XCTFail()
            }
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertTrue(dependenciesHelper.tappAffiliateService.secretsCalled)
        XCTAssertEqual(dependenciesHelper.keychainHelper.saveCalledCount, 2)
        XCTAssertTrue(dependenciesHelper.tappAffiliateService.fetchLinkDataCalled)
    }

    func testFetchOriginLinkDataMissingData() {
        sut.fetchOriginLinkData { result in
            switch result {
            case .success:
                XCTFail()
            case .failure(let error):
                guard let error = error as? TappServiceError else {
                    XCTFail()
                    return
                }
                switch error {
                case .notFound:
                    break
                default:
                    XCTFail()
                }
            }
        }
    }

    func testFetchOriginLinkDataExistingData() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.keychainHelper.configObject?.set(originURL: url)
        dependenciesHelper.keychainHelper.configObject?.set(originAttributedTappURL: url)
        dependenciesHelper.keychainHelper.configObject?.set(originInfluencer: "influencer")

        let data: [String: String?] = ["key1": "value1", "key2": nil]
        dependenciesHelper.keychainHelper.configObject?.set(originData: data)

        sut.fetchOriginLinkData { result in
            switch result {
            case .success(let dto):
                XCTAssertEqual(dto.data, ["key1": "value1"])
            case .failure:
                XCTFail()
            }
        }
    }

    func testDidReceiveDeferredLinkWithNilDelegate() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.tappAffiliateService.shouldProcessURL = true
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: url)

        sut.didReceiveDeferredLink(url)
        Thread.sleep(forTimeInterval: 1.0)

        XCTAssertTrue(dependenciesHelper.tappAffiliateService.handleImpressionCalled)
        XCTAssertTrue(dependenciesHelper.tappAffiliateService.fetchLinkDataCalled)
    }

    // Origin link data must be stored even when no delegate is set, so fetchOriginLinkData can return it.
    func testDidReceiveDeferredLinkWithNilDelegateStoresOriginData() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: url)
        let dto = TappDeferredLinkDataDTO(tappURL: url, attributedTappURL: url, influencer: "influencer", data: nil)
        dependenciesHelper.tappAffiliateService.fetchLinkDataDTO = dto

        sut.didReceiveDeferredLink(url)
        Thread.sleep(forTimeInterval: 1.0)

        XCTAssertNil(sut.delegate)
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.originURL, url)
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.originInfluencer, "influencer")
    }

    // Under an MMP affiliate a URL must be a Tapp URL and be recognised by the MMP service.
    func testShouldProcessURLWithMMPAffiliate() {
        let overrideSut = TappWithOverrideServiceMock(dependencies: dependenciesHelper.dependencies)
        dependenciesHelper.keychainHelper.configObject = adjustConfig
        let url = URL(string: "https://tapp.so")!

        dependenciesHelper.tappAffiliateService.shouldProcessURL = true
        overrideSut.overrideServiceMock.shouldProcessURL = true
        XCTAssertTrue(overrideSut.shouldProcess(url: url))

        dependenciesHelper.tappAffiliateService.shouldProcessURL = false
        overrideSut.overrideServiceMock.shouldProcessURL = true
        XCTAssertFalse(overrideSut.shouldProcess(url: url), "not a Tapp URL")

        dependenciesHelper.tappAffiliateService.shouldProcessURL = true
        overrideSut.overrideServiceMock.shouldProcessURL = false
        XCTAssertFalse(overrideSut.shouldProcess(url: url), "not recognised by the MMP service")
    }

    // Without an override service linked, an MMP affiliate cannot process any URL.
    func testShouldProcessURLWithMMPAffiliateAndNoOverrideService() {
        dependenciesHelper.keychainHelper.configObject = adjustConfig
        dependenciesHelper.tappAffiliateService.shouldProcessURL = true
        XCTAssertFalse(sut.shouldProcess(url: URL(string: "https://tapp.so")!))
    }

    // fetchLinkData applies the same check as shouldProcess.
    func testFetchLinkDataWithMMPAffiliateNotRecognisedByMMPService() {
        let overrideSut = TappWithOverrideServiceMock(dependencies: dependenciesHelper.dependencies)
        dependenciesHelper.keychainHelper.configObject = adjustConfig
        dependenciesHelper.tappAffiliateService.shouldProcessURL = true
        overrideSut.overrideServiceMock.shouldProcessURL = false

        let expectation = expectation(description: "testFetchLinkDataWithMMPAffiliateNotRecognisedByMMPService")
        overrideSut.internalFetchLinkData(for: URL(string: "https://tapp.so")!) { result in
            switch result {
            case .success:
                XCTFail()
            case .failure(let error):
                guard case TappServiceError.unprocessableEntity = error else {
                    XCTFail()
                    return
                }
            }
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertFalse(dependenciesHelper.tappAffiliateService.fetchLinkDataCalled)
    }

    // A cached app token initialises the MMP service even when the keys request fails.
    func testInitializeEngineInitializesMMPServiceFromCachedToken() {
        let queue = DispatchQueue(label: "testInitializeEngineCachedToken")
        let overrideSut = TappWithOverrideServiceMock(dependencies: dependenciesHelper.dependencies, dispatchQueue: queue)
        let storedConfig = adjustConfig
        storedConfig.set(appToken: "adjustSecret")
        dependenciesHelper.keychainHelper.configObject = storedConfig
        dependenciesHelper.tappAffiliateService.secretsError = TappTestsError.secrets

        let expectation = expectation(description: "testInitializeEngineInitializesMMPServiceFromCachedToken")
        overrideSut.initializeEngine { result in
            if case .success = result {
                XCTFail("the keys request failed")
            }
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertEqual(overrideSut.overrideServiceMock.initializeCalledCount, 1)
        XCTAssertEqual(overrideSut.overrideServiceMock.initializeEnvironment, .sandbox)
        XCTAssertTrue(dependenciesHelper.keychainHelper.config!.hasProcessedReferralEngine)
    }

    // With no cached app token the MMP service waits for the keys request, and is initialised once.
    func testInitializeEngineWithoutCachedTokenInitializesMMPServiceOnce() {
        let queue = DispatchQueue(label: "testInitializeEngineNoCachedToken")
        let overrideSut = TappWithOverrideServiceMock(dependencies: dependenciesHelper.dependencies, dispatchQueue: queue)
        dependenciesHelper.keychainHelper.configObject = adjustConfig
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "adjustSecret", brandedURL: URL(string: "https://tapp.so")!)

        let expectation = expectation(description: "testInitializeEngineWithoutCachedTokenInitializesMMPServiceOnce")
        overrideSut.initializeEngine { _ in
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertEqual(overrideSut.overrideServiceMock.initializeCalledCount, 1)
        XCTAssertEqual(dependenciesHelper.keychainHelper.config?.appToken, "adjustSecret")
    }

    // The Tapp service needs the branded URL from the keys request, so it is never initialised from the cache.
    func testInitializeEngineDoesNotInitializeTappServiceFromCachedToken() {
        let storedConfig = config
        storedConfig.set(appToken: "tappSecret")
        dependenciesHelper.keychainHelper.configObject = storedConfig
        dependenciesHelper.tappAffiliateService.secretsError = TappTestsError.secrets

        let expectation = expectation(description: "testInitializeEngineDoesNotInitializeTappServiceFromCachedToken")
        sut.initializeEngine { _ in
            expectation.fulfill()
        }
        waitForExpectations(timeout: 1.0)

        XCTAssertFalse(dependenciesHelper.tappAffiliateService.initializeCalled)
    }

    func testDidReceiveDeferredLinkWithDelegate() {
        let url = URL(string: "https://tapp.so")!
        dependenciesHelper.tappAffiliateService.shouldProcessURL = true
        dependenciesHelper.keychainHelper.configObject = config
        dependenciesHelper.tappAffiliateService.secretsDataTask = .init()
        dependenciesHelper.tappAffiliateService.secretsResponse = SecretsResponse(secret: "secret", brandedURL: url)
        sut.delegate = tappDelegate
        let dto = TappDeferredLinkDataDTO(tappURL: url, attributedTappURL: url, influencer: "influencer", data: nil)
        dependenciesHelper.tappAffiliateService.fetchLinkDataDTO = dto

        sut.didReceiveDeferredLink(url)
        Thread.sleep(forTimeInterval: 1.0)

        XCTAssertTrue(dependenciesHelper.tappAffiliateService.handleImpressionCalled)
        XCTAssertTrue(dependenciesHelper.tappAffiliateService.fetchLinkDataCalled)
        XCTAssertEqual(dependenciesHelper.keychainHelper.saveCalledCount, 3)
        XCTAssertTrue(tappDelegate.didOpenApplicationCalled)
        XCTAssertNotNil(tappDelegate.didOpenApplicationData)
        XCTAssertEqual(tappDelegate.didOpenApplicationData?.tappURL, dto.tappURL)
        XCTAssertEqual(tappDelegate.didOpenApplicationData?.attributedTappURL, dto.attributedTappURL)
        XCTAssertEqual(tappDelegate.didOpenApplicationData?.influencer, dto.influencer)
        XCTAssertEqual(tappDelegate.didOpenApplicationData?.data, dto.data)
    }

    func testDidReceiveTCResponse() {
        let response = TCResponse.response(error: true, hasMessage: false)
        sut.delegate = tappDelegate
        sut.didReceive(tc: response)
        XCTAssertTrue(tappDelegate.didOpenApplicationCalled)
        XCTAssertNotNil(tappDelegate.didOpenApplicationData)
        XCTAssertEqual(tappDelegate.didOpenApplicationData?.tappURL, response.tappURL)
        XCTAssertEqual(tappDelegate.didOpenApplicationData?.attributedTappURL, response.attributedTappURL)
        XCTAssertEqual(tappDelegate.didOpenApplicationData?.influencer, response.influencer)
        XCTAssertEqual(tappDelegate.didOpenApplicationData?.data, response.data)
        XCTAssertNotNil(dependenciesHelper.tappAffiliateService.handleImpressionCalled)
    }
}

private extension TappTests {
    var adjustConfig: TappConfiguration {
        return TappConfiguration(authToken: "authToken123",
                                 env: .sandbox,
                                 tappToken: "tappToken123",
                                 affiliate: .adjust,
                                 bundleID: "bundleID123")
    }

    var config: TappConfiguration {
        return TappConfiguration(authToken: "authToken123",
                                 env: .sandbox,
                                 tappToken: "tappToken123",
                                 affiliate: .tapp,
                                 bundleID: "bundleID123")
    }
}

enum TappTestsError: Error {
    case undefined
    case secrets
}
