import Foundation

/// The 36 pictures in handoff/06_SCREENS and how to open each native twin.
/// Screen names and extra arguments: docs/LAUNCH-ARGS.md (screens agent).
struct ScreenCase {
    /// File name without .png, the same as in 06_SCREENS.
    let shot: String
    /// Launch arguments after `-preview`.
    let args: [String]
    /// Identifier that proves the right screen is up (nil: any `screen.*`).
    let expect: String?
}

enum ScreenCatalog {
    static let all: [ScreenCase] = [
        ScreenCase(shot: "01_splash", args: ["-screen", "splash"], expect: "screen.splash"),
        ScreenCase(shot: "02_onboarding_welcome", args: ["-screen", "onboarding"], expect: "screen.onboarding"),
        ScreenCase(shot: "03_tutorial_level_1", args: ["-screen", "tutorial1"], expect: "screen.play"),
        ScreenCase(shot: "04_tutorial_level_2", args: ["-screen", "tutorial2"], expect: "screen.play"),
        ScreenCase(shot: "05_tutorial_level_3", args: ["-screen", "tutorial3"], expect: "screen.play"),
        ScreenCase(shot: "06_home", args: ["-screen", "home"], expect: "screen.home"),
        ScreenCase(shot: "07_map", args: ["-screen", "map", "-level", "28"], expect: "screen.map"),
        ScreenCase(shot: "08_play_lily_pond", args: ["-screen", "play", "-level", "27", "-nointro"], expect: "screen.play"),
        ScreenCase(shot: "09_play_candy_swamp", args: ["-screen", "play", "-level", "52", "-nointro"], expect: "screen.play"),
        ScreenCase(shot: "10_play_mushroom_marsh", args: ["-screen", "play", "-level", "110", "-nointro"], expect: "screen.play"),
        ScreenCase(shot: "11_play_moonlit_bog", args: ["-screen", "play", "-level", "201", "-nointro"], expect: "screen.play"),
        ScreenCase(shot: "12_pause", args: ["-screen", "pause", "-level", "28"], expect: "screen.pause"),
        ScreenCase(shot: "13_win", args: ["-screen", "win", "-level", "27", "-stars", "3"], expect: "screen.win"),
        ScreenCase(shot: "14_rescue_offer", args: ["-screen", "rescue", "-level", "30"], expect: "screen.rescue"),
        ScreenCase(shot: "15_lost", args: ["-screen", "lost", "-level", "28"], expect: "screen.lost"),
        ScreenCase(shot: "16_daily_picture", args: ["-screen", "daily"], expect: "screen.daily"),
        ScreenCase(shot: "17_candy_rain_start", args: ["-screen", "rain"], expect: "screen.rain"),
        ScreenCase(shot: "18_candy_rain_play", args: ["-screen", "rainplay"], expect: "screen.rainplay"),
        ScreenCase(shot: "19_candy_rain_over", args: ["-screen", "rainover"], expect: "screen.rainover"),
        ScreenCase(shot: "20_gallery", args: ["-screen", "gallery", "-world", "1"], expect: "screen.gallery"),
        ScreenCase(shot: "21_hats", args: ["-screen", "hats"], expect: "screen.hats"),
        ScreenCase(shot: "22_shop", args: ["-screen", "shop"], expect: "screen.shop"),
        ScreenCase(shot: "23_no_ads_pass_year", args: ["-screen", "paywall", "-plan", "year"], expect: "screen.paywall"),
        ScreenCase(shot: "24_no_ads_pass_month", args: ["-screen", "paywall", "-plan", "month"], expect: "screen.paywall"),
        ScreenCase(shot: "25_settings", args: ["-screen", "settings"], expect: "screen.settings"),
        ScreenCase(shot: "26_booster_offer", args: ["-screen", "booster", "-kind", "lick", "-level", "28"], expect: "screen.booster"),
        ScreenCase(shot: "27_booster_unlocked", args: ["-screen", "unlock", "-kind", "shuffle", "-level", "7"], expect: "screen.unlock"),
        ScreenCase(shot: "28_gift", args: ["-screen", "gift"], expect: "screen.gift"),
        ScreenCase(shot: "29_twist_gold", args: ["-screen", "twist", "-kind", "gold", "-level", "9"], expect: "screen.twist"),
        ScreenCase(shot: "30_twist_ice", args: ["-screen", "twist", "-kind", "ice", "-level", "21"], expect: "screen.twist"),
        ScreenCase(shot: "31_twist_mystery", args: ["-screen", "twist", "-kind", "mystery", "-level", "36"], expect: "screen.twist"),
        ScreenCase(shot: "32_twist_pair", args: ["-screen", "twist", "-kind", "pair", "-level", "51"], expect: "screen.twist"),
        ScreenCase(shot: "33_twist_sleepy", args: ["-screen", "twist", "-kind", "sleepy", "-level", "101"], expect: "screen.twist"),
        ScreenCase(shot: "34_twist_snail", args: ["-screen", "twist", "-kind", "snail", "-level", "151"], expect: "screen.twist"),
        ScreenCase(shot: "35_twist_key", args: ["-screen", "twist", "-kind", "key", "-level", "201"], expect: "screen.twist"),
        ScreenCase(shot: "36_ad_placeholder", args: ["-screen", "ad"], expect: "screen.ad"),
    ]

    /// M2 acceptance levels (01-DEVELOPER-AGENT.md).
    static let m2Levels = [1, 52, 110, 201, 300]
}
