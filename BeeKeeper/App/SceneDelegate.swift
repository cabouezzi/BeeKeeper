import SwiftUI
import UIKit
import AVFAudio

@MainActor
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let dependencies = AppContainer.shared
    private var returnedFromBackground = false

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        self.window = window

        if !SettingsManager.shared.hasAcceptedTerms {
            let terms = TermsAndConditionsView { [weak self] in
                SettingsManager.shared.hasAcceptedTerms = true
                self?.launchFlow(window)
            }
            window.rootViewController = UIHostingController(rootView: terms)
            window.makeKeyAndVisible()
            return
        }

        launchFlow(window)
    }

    private func launchFlow(_ window: UIWindow) {
        let launchView = LaunchView(frame: window.frame)
        let launchController = UIViewController()
        launchController.view = launchView

        let navigationController = UINavigationController(rootViewController: launchController)
        navigationController.isNavigationBarHidden = true
        window.rootViewController = navigationController
        window.makeKeyAndVisible()

        Task { @MainActor in
            if !SFXManager.audioDisabledForTests {
                do {
                    try AVAudioSession.sharedInstance().setCategory(.soloAmbient)
                } catch {
                    dependencies.loggingService.log(.error, .audioSessionSetupFailed, fields: logFailureFields(error))
                }
            }
            do {
                _ = SFXManager.shared
                _ = EvolutionResearchManager.shared

                let savedState = try await dependencies.startup.loadGame()
                let isTutorial = savedState == nil
                SettingsManager.shared.isFirstLogin = isTutorial
                let initial = savedState ?? NewGameState.make(at: .now, makeID: UUID.init)
                let startupTime = Date.now
                if !isTutorial {
                    var checked = initial
                    try GameReducer.reduce(state: &checked, event: .advanceTime(to: startupTime, offline: true))
                }
                try GameManager.shared.applyProjection(initial)
                launchView.progress.setProgress(0.5, animated: true)

                dependencies.gameStore.onStateChange = { [loggingService = dependencies.loggingService] state in
                    do { try GameManager.shared.applyProjection(state) }
                    catch {
                        loggingService.log(.error, .projectionFailed, fields: logFailureFields(error))
                        ErrorReporter.show(error)
                    }
                }
                try dependencies.gameStore.start(state: initial, persistenceEnabled: !isTutorial)
                if !isTutorial {
                    try dependencies.gameStore.send(.advanceTime(to: startupTime, offline: true))
                }

                let controller: ApiaryViewController = isTutorial
                    ? TutorialViewController(frame: window.frame)
                    : ApiaryViewController(frame: window.frame)
                launchView.progress.setProgress(1, animated: true)
                navigationController.setViewControllers([controller], animated: false)
            } catch {
                dependencies.loggingService.log(.error, .startupFailed, fields: logFailureFields(error))
                launchView.showError("Unable to load game")
                let alert = UIAlertController(title: "Unable to load game", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Retry", style: .default) { [weak self] _ in
                    self?.launchFlow(window)
                })
                navigationController.present(alert, animated: true)
            }
        }
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        returnedFromBackground = true
        guard dependencies.gameStore.state != nil else { return }
        var taskID = UIBackgroundTaskIdentifier.invalid
        taskID = UIApplication.shared.beginBackgroundTask(withName: "Save Game") {
            if taskID != .invalid {
                self.dependencies.gameStore.reportBackgroundExpiration()
                UIApplication.shared.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
        Task { @MainActor in
            defer {
                if taskID != .invalid {
                    UIApplication.shared.endBackgroundTask(taskID)
                    taskID = .invalid
                }
            }
            do {
                try await dependencies.gameStore.flush()
            } catch {
                dependencies.loggingService.log(.error, .saveBackgroundFailed, fields: logFailureFields(error))
                ErrorReporter.show(error)
            }
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        guard returnedFromBackground, dependencies.gameStore.state != nil else { return }
        returnedFromBackground = false
        do {
            try dependencies.gameStore.send(.advanceTime(to: .now, offline: true))
        } catch {
            ErrorReporter.show(error)
        }
    }
}
