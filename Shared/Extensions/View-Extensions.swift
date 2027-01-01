//
//  View-Extensions.swift
//  Cronica (iOS)
//
//  Created by Alexandre Madeira on 20/12/22.
//

import SwiftUI

#if !os(watchOS)
/// Cronica-local feedback kinds so call sites never reference `SensoryFeedback` directly
/// (required for visionOS deployment targets below 26.0).
enum CronicaSensoryFeedback {
    case selection
    case success
}
#endif

extension View {
    /// This function is responsible for creating an action popup in SwiftUI.
    /// - Parameters:
    ///   - isShowing: A binding to a Boolean value that determines whether the action popup is currently being shown or not.
    ///   - item: An optional ActionPopupItems value representing the specific action item associated with the popup.
    /// - Returns: The function applies the ConfirmationPopupModifier view modifier to the content view that is passed as an argument. The modifier configures the overlay and behavior of the action popup.
    func actionPopup(isShowing: Binding<Bool>, for item: ActionPopupItems?) -> some View {
        modifier(ConfirmationPopupModifier(isShowing: isShowing, item: item))
    }
    func watchlistContextMenu(item: WatchlistItem,
                              isWatched: Binding<Bool>,
                              isFavorite: Binding<Bool>,
                              isPin: Binding<Bool>,
                              isArchive: Binding<Bool>,
                              showNote: Binding<Bool>,
                              showCustomList: Binding<Bool>,
                              popupType: Binding<ActionPopupItems?>,
                              showPopup: Binding<Bool>) -> some View {
        modifier(WatchlistItemContextMenu(item: item,
                                          isWatched: isWatched,
                                          isFavorite: isFavorite,
                                          isPin: isPin,
                                          isArchive: isArchive,
                                          showNote: showNote,
                                          showCustomListView: showCustomList,
                                          popupType: popupType,
                                          showPopup: showPopup))
    }
    
    func itemContentContextMenu(item: ItemContent,
                                isWatched: Binding<Bool>,
                                showPopup: Binding<Bool>,
                                isInWatchlist: Binding<Bool>,
                                showNote: Binding<Bool>,
                                showCustomList: Binding<Bool>,
                                popupType: Binding<ActionPopupItems?>,
                                isFavorite: Binding<Bool>,
                                isPin: Binding<Bool>,
                                isArchive: Binding<Bool>) -> some View {
        modifier(ItemContentContextMenu(item: item,
                                        showPopup: showPopup,
                                        isInWatchlist: isInWatchlist,
                                        isWatched: isWatched,
                                        isFavorite: isFavorite,
                                        isPin: isPin,
                                        isArchive: isArchive,
                                        showNote: showNote,
                                        showCustomListView: showCustomList,
                                        popupType: popupType))
    }
    
    func searchItemContextMenu(item: SearchItemContent,
                               showPopup: Binding<Bool>,
                               isInWatchlist: Binding<Bool>,
                               isWatched: Binding<Bool>,
                               showNote: Binding<Bool>,
                               showCustomList: Binding<Bool>,
                               popupType: Binding<ActionPopupItems?>) -> some View {
        modifier(SearchItemContentContextMenu(item: item,
                                              showPopup: showPopup,
                                              isInWatchlist: isInWatchlist,
                                              isWatched: isWatched,
                                              showNote: showNote,
                                              showCustomListView: showCustomList,
                                              popupType: popupType))
    }
    
    func applyHoverEffect() -> some View {
        modifier(HoverEffectModifier())
    }

    /// Line limit for text in rows and grids. Lifted at accessibility text sizes, where a couple of
    /// lines would cut most titles.
    func rowLineLimit(_ limit: Int) -> some View {
        modifier(AccessibleLineLimitModifier(limit: limit, isInRail: false))
    }

    /// Line limit for captions in horizontal rails. Lazy stacks size themselves from the first
    /// cards, so accessibility text sizes get more lines with a fixed height instead of no limit.
    func railLineLimit(_ limit: Int) -> some View {
        modifier(AccessibleLineLimitModifier(limit: limit, isInRail: true))
    }

    /// Caps text drawn inside fixed-size artwork, where larger text would only be cut off.
    func artworkTextSize() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    func appTheme() -> some View {
        modifier(AppThemeModifier())
    }
    
    func appTint() -> some View {
        modifier(AppTintModifier())
    }

    /// System loading indicator used across primary screens.
    func cronicaLoadingOverlay(_ isLoading: Bool) -> some View {
        overlay {
            if isLoading {
                ProgressView()
#if !os(watchOS)
                    .controlSize(.large)
#endif
                    .accessibilityLabel(String(localized: "Loading"))
            }
        }
    }

    /// Standard retry alert for recoverable network errors.
    func cronicaErrorAlert(
        isPresented: Binding<Bool>,
        title: String = String(localized: "Something Went Wrong"),
        message: String = String(localized: "Check your connection and try again."),
        retry: @escaping () -> Void
    ) -> some View {
        alert(title, isPresented: isPresented) {
            Button(String(localized: "Retry"), action: retry)
            Button(String(localized: "Cancel"), role: .cancel) { }
        } message: {
            Text(message)
        }
    }

    /// Adds the system-standard Done button for modal sheets.
    func nativeSheetDismissToolbar(action: @escaping () -> Void) -> some View {
        toolbar {
#if os(macOS)
            ToolbarItem(placement: .cancellationAction) {
                Button("Done", action: action)
            }
#else
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: action)
            }
#endif
        }
    }

#if !os(watchOS)
    @ViewBuilder
    func cronicaSensoryFeedback<T: Equatable>(_ feedback: CronicaSensoryFeedback, trigger: T) -> some View {
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, visionOS 26.0, *) {
            switch feedback {
            case .selection:
                self.sensoryFeedback(.selection, trigger: trigger)
            case .success:
                self.sensoryFeedback(.success, trigger: trigger)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func cronicaSensoryFeedback<T: Equatable>(
        _ feedback: CronicaSensoryFeedback,
        trigger: T,
        condition: @escaping (T, T) -> Bool
    ) -> some View {
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, visionOS 26.0, *) {
            switch feedback {
            case .selection:
                self.sensoryFeedback(.selection, trigger: trigger, condition: condition)
            case .success:
                self.sensoryFeedback(.success, trigger: trigger, condition: condition)
            }
        } else {
            self
        }
    }
#endif
}

private struct AccessibleLineLimitModifier: ViewModifier {
    let limit: Int
    let isInRail: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        if !dynamicTypeSize.isAccessibilitySize {
            content.lineLimit(limit)
        } else if isInRail {
            // The cards have a fixed width, so the largest sizes would break words apart.
            content
                .lineLimit(max(limit, 3), reservesSpace: true)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        } else {
            content.lineLimit(nil)
        }
    }
}

/// Lays a thumbnail and its text side by side, or stacked at accessibility text sizes so the text
/// gets the full width.
struct ThumbnailRowLayout<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ViewBuilder let content: Content

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        layout { content }
    }
}
