import Foundation

/// 构建时由 CI 注入（tools/make_prefill.py）；仓库内默认留空 → App 自动进入演示模式。
enum Prefill {
    static let tokyoURL = ""
    static let tokyoToken = ""
    static let hzURL = ""
    static let hzToken = ""
}
