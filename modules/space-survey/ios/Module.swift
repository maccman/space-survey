#if canImport(ExpoModulesCore)
  import ExpoModulesCore
  import SwiftUI

  public class SpaceSurveyModule: Module {
    public func definition() -> ModuleDefinition {
      Name("SpaceSurvey")
      View(SurveyHost.self) {}
    }
  }

  final class SurveyHost: ExpoView {
    private let host = UIHostingController(rootView: LibraryView())
    required init(appContext: AppContext? = nil) {
      super.init(appContext: appContext)
      backgroundColor = UIColor(white: 0.97, alpha: 1)
    }
    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil {
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
        return
      }
      guard host.parent == nil else { return }
      var nextResponder: UIResponder? = self
      while let current = nextResponder {
        if let parent = current as? UIViewController {
          parent.addChild(host)
          addSubview(host.view)
          host.view.frame = bounds
          host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
          host.didMove(toParent: parent)
          return
        }
        nextResponder = current.next
      }
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      host.view.frame = bounds
    }
  }
#endif
