//
//  LNKWidgets.swift
//  LNK Widgets
//
//  Created by Javier Gomez on 12/30/26.
//

import AppIntents
import SwiftUI
import WidgetKit

// Buttons that open LNK Wallet on its camera. They hold no vault data and need no access to it.
@main
struct LNKWidgets: WidgetBundle {
    var body: some Widget {
        QuickCameraWidget()
        if #available(iOS 18.0, *) {
            QuickCameraControl()
        }
    }
}

// MARK: — Home and Lock Screen

struct QuickCameraWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickCameraWidget", provider: QuickCameraProvider()) { _ in
            QuickCameraWidgetView()
        }
        .configurationDisplayName("quickcamera.widget.name")
        .description("quickcamera.widget.description")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct QuickCameraEntry: TimelineEntry {
    let date: Date
}

struct QuickCameraProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickCameraEntry {
        QuickCameraEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (QuickCameraEntry) -> Void) {
        completion(QuickCameraEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickCameraEntry>) -> Void) {
        completion(Timeline(entries: [QuickCameraEntry(date: .now)], policy: .never))
    }
}

struct QuickCameraWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(QuickCameraRequest.url)
            .containerBackground(Color(.backgroundPrimary), for: .widget)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("quickcamera.widget.name"))
    }

    @ViewBuilder
    private var content: some View {
        if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "camera.fill").font(.title2)
            }
        } else {
            VStack(alignment: .leading) {
                Image(systemName: "camera.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Color(.accentImages))
                Spacer()
                Text("quickcamera.widget.name")
                    .font(.headline)
                    .foregroundStyle(Color(.textPrimary))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: — Control Center, Lock Screen buttons and Action button

@available(iOS 18.0, *)
struct QuickCameraControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "QuickCameraControl") {
            ControlWidgetButton(action: CaptureQuickCameraIntent()) {
                Label("quickcamera.widget.name", systemImage: "camera.fill")
            }
        }
        .displayName("quickcamera.widget.name")
        .description("quickcamera.widget.description")
    }
}
