//! A game's language when nobody chose one (`settings::apply_default_language`, run by `prepare_boot` after the settings and env.txt): the one its settings sheet SHOWS (the launcher row's default),
//! so the sheet and the game agree, in iBuilder and in an exported game (its launcher.json travels with it). A saved choice, an env.txt line or a harness's variable wins.

mod common;

use common::*;
use ibuilder_pipeline::env::Env;
use ibuilder_pipeline::settings::{
    apply_default_language, apply_default_pad_letters, apply_env_files, apply_game_settings, launcher_default_language,
};

const TID: &str = "010095300B6A4000";

fn launcher(default: &str) -> String {
    format!(
        "{{\"game\": \"{TID}\", \"settings\": [{{\"env\": \"DM_FPS_TARGET\", \"kind\": \"choice\", \"default\": \"30\", \"options\": [[\"30\", \"30\"], [\"60\", \"60\"]]}}, \
         {{\"env\": \"DM_LANG\", \"kind\": \"choice\", \"section\": \"Game\", \"label\": \"Game language\", \"default\": \"{default}\", \"options\": [[\"en-US\", \"American English\"], [\"ru\", \"Russian\"], [\"en-GB\", \"British English\"]]}}]}}"
    )
}

#[test]
fn switch_play_defaults_only_fill_unset_supported_options() {
    for (saved, lang, letters) in [
        ("", "zh-Hans", "1"),
        ("DM_LANG\ten-US\nDM_PAD_LETTERS\t0\n", "en-US", "0"),
    ] {
        let mut fx = Fx::new();
        fx.profile(&format!("title_id\t{TID}\n"));
        write(fx.p(&format!("games/{TID}/launcher.json")), r#"{"settings":[
            {"env":"DM_LANG","kind":"choice","default":"en-US","options":[["en-US","English"],["zh-Hant","Traditional"],["zh-Hans","Simplified"]]},
            {"env":"DM_PAD_LETTERS","kind":"toggle","on":"1","off":"0","default":"0"}
        ]}"#);
        write(fx.p(&format!("games/{TID}/settings.tsv")), saved);
        apply_game_settings(&fx.ctx);
        apply_default_language(&fx.ctx);
        apply_default_pad_letters(&fx.ctx);
        assert_eq!(fx.env.get("DM_LANG").as_deref(), Some(lang));
        assert_eq!(fx.env.get("DM_PAD_LETTERS").as_deref(), Some(letters));
    }
}

#[test]
fn no_choice_takes_the_language_the_sheet_shows() {
    let mut fx = Fx::new();
    fx.profile(&format!("title_id\t{TID}\n"));
    write(
        fx.p(&format!("games/{TID}/launcher.json")),
        launcher("en-US"),
    );
    assert_eq!(
        launcher_default_language(&fx.ctx, TID).as_deref(),
        Some("en-US")
    );
    assert!(
        apply_game_settings(&fx.ctx).is_empty(),
        "no settings.tsv: nothing chosen"
    );
    assert_eq!(apply_default_language(&fx.ctx).as_deref(), Some("en-US"));
    assert_eq!(fx.env.get("DM_LANG").as_deref(), Some("en-US"));
    apply_default_pad_letters(&fx.ctx);
    assert_eq!(fx.env.get("DM_PAD_LETTERS"), None);
    assert!(
        fx.log
            .contains("game settings: DM_LANG=en-US (no language chosen"),
        "{:?}",
        fx.log.lines()
    );
    // a sheet that shows another language (the game does not list American English): the game gets THAT one, not the host's en-US
    let mut fx = Fx::new();
    fx.profile(&format!("title_id\t{TID}\n"));
    write(
        fx.p(&format!("games/{TID}/launcher.json")),
        launcher("en-GB"),
    );
    assert_eq!(apply_default_language(&fx.ctx).as_deref(), Some("en-GB"));
}

#[test]
fn a_saved_choice_an_env_txt_line_or_the_environment_wins() {
    let mut fx = Fx::new();
    fx.profile(&format!("title_id\t{TID}\n"));
    write(
        fx.p(&format!("games/{TID}/launcher.json")),
        launcher("en-US"),
    );
    write(fx.p(&format!("games/{TID}/settings.tsv")), "DM_LANG\tru\n");
    apply_game_settings(&fx.ctx);
    assert_eq!(apply_default_language(&fx.ctx), None);
    assert_eq!(fx.env.get("DM_LANG").as_deref(), Some("ru"));
    let mut fx = Fx::new();
    fx.profile(&format!("title_id\t{TID}\n"));
    write(
        fx.p(&format!("games/{TID}/launcher.json")),
        launcher("en-US"),
    );
    write(fx.p(&format!("games/{TID}/env.txt")), "DM_LANG=ja\n");
    apply_game_settings(&fx.ctx);
    apply_env_files(&fx.ctx);
    assert_eq!(
        apply_default_language(&fx.ctx),
        None,
        "env.txt ran first and named it"
    );
    assert_eq!(fx.env.get("DM_LANG").as_deref(), Some("ja"));
    let mut fx = Fx::new();
    fx.profile(&format!("title_id\t{TID}\n"));
    write(
        fx.p(&format!("games/{TID}/launcher.json")),
        launcher("en-US"),
    );
    fx.env.set("DM_LANG", "fr");
    assert_eq!(apply_default_language(&fx.ctx), None);
    assert_eq!(fx.env.get("DM_LANG").as_deref(), Some("fr"));
}

#[test]
fn no_launcher_json_or_no_language_row_sets_nothing() {
    let mut fx = Fx::new();
    fx.profile(&format!("title_id\t{TID}\n"));
    assert_eq!(apply_default_language(&fx.ctx), None);
    write(
        fx.p(&format!("games/{TID}/launcher.json")),
        "{\"settings\": [{\"env\": \"DM_FPS_TARGET\", \"default\": \"30\"}]}",
    );
    assert_eq!(apply_default_language(&fx.ctx), None);
    write(fx.p(&format!("games/{TID}/launcher.json")), "not json");
    assert_eq!(apply_default_language(&fx.ctx), None);
    assert_eq!(fx.env.get("DM_LANG"), None);
    let fx = Fx::new();
    assert_eq!(apply_default_language(&fx.ctx), None, "no title id");
}
