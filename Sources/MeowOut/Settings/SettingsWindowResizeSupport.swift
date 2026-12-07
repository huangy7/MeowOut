// Sources/MeowOut/Settings/SettingsWindowResizeSupport.swift
import AppKit

/// 设置窗口的尺寸锚点：精简版只保留单一紧凑布局，不再有可扩展的双栏工作台。
/// 保留此类型是因为窗口自动保存名需要在 AppWindowManager 与设置窗口之间共用。
struct SettingsWindowResizeBridge {
    static let compactAutosaveName = "MeowOutSettingsWindowV2"
}
