pub mod file_types;
#[path = "cookies/mod.rs"]
pub mod cookies;
#[path = "cookie_restore/mod.rs"]
pub mod cookie_restore;
#[path = "credentials/mod.rs"]
pub mod credentials;
#[path = "logins_json/mod.rs"]
pub mod logins_json;
#[path = "autofill/mod.rs"]
pub mod autofill;
#[path = "browser_profile/mod.rs"]
pub mod browser_profile;
#[path = "history/mod.rs"]
pub mod history;
#[path = "leveldb_store/mod.rs"]
pub mod leveldb_store;
#[path = "json_artifact/mod.rs"]
pub mod json_artifact;
#[path = "domain_detect/mod.rs"]
pub mod domain_detect;
#[path = "account_token/mod.rs"]
pub mod account_token;
#[path = "restore_token/mod.rs"]
pub mod restore_token;
#[path = "client_tokens/mod.rs"]
pub mod client_tokens;
#[path = "mail_artifact/mod.rs"]
pub mod mail_artifact;
#[path = "ftp_artifact/mod.rs"]
pub mod ftp_artifact;
#[path = "notice/mod.rs"]
pub mod notice;
#[path = "host_telemetry/mod.rs"]
pub mod host_telemetry;
#[path = "app_artifacts/mod.rs"]
pub mod app_artifacts;
#[path = "debug_log/mod.rs"]
pub mod debug_log;
#[path = "screenshot/mod.rs"]
pub mod screenshot;
#[path = "grabber_artifact/mod.rs"]
pub mod grabber_artifact;
#[path = "checker_artifact/mod.rs"]
pub mod checker_artifact;
#[path = "vpn_config/mod.rs"]
pub mod vpn_config;
#[path = "source_marker/mod.rs"]
pub mod source_marker;
#[path = "channel_image/mod.rs"]
pub mod channel_image;
#[path = "numeric_id/mod.rs"]
pub mod numeric_id;
#[path = "text_artifact/mod.rs"]
pub mod text_artifact;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Function {
    Session,
    Autofill,
    Browser,
    Domain,
    Account,
    Notice,
    Host,
    Matrix,
}

pub const TYPE_CATALOGS: &[(Function, &[file_types::FileType])] = &[
    (Function::Session, cookies::FILE_TYPES),
    (Function::Session, cookie_restore::FILE_TYPES),
    (Function::Session, credentials::FILE_TYPES),
    (Function::Session, logins_json::FILE_TYPES),
    (Function::Autofill, autofill::FILE_TYPES),
    (Function::Browser, browser_profile::FILE_TYPES),
    (Function::Browser, history::FILE_TYPES),
    (Function::Browser, leveldb_store::FILE_TYPES),
    (Function::Browser, json_artifact::FILE_TYPES),
    (Function::Domain, domain_detect::FILE_TYPES),
    (Function::Account, account_token::FILE_TYPES),
    (Function::Account, restore_token::FILE_TYPES),
    (Function::Account, client_tokens::FILE_TYPES),
    (Function::Account, mail_artifact::FILE_TYPES),
    (Function::Account, ftp_artifact::FILE_TYPES),
    (Function::Notice, notice::FILE_TYPES),
    (Function::Host, host_telemetry::FILE_TYPES),
    (Function::Host, app_artifacts::FILE_TYPES),
    (Function::Host, debug_log::FILE_TYPES),
    (Function::Host, screenshot::FILE_TYPES),
    (Function::Host, grabber_artifact::FILE_TYPES),
    (Function::Host, checker_artifact::FILE_TYPES),
    (Function::Host, vpn_config::FILE_TYPES),
    (Function::Matrix, source_marker::FILE_TYPES),
    (Function::Matrix, channel_image::FILE_TYPES),
    (Function::Matrix, numeric_id::FILE_TYPES),
    (Function::Matrix, text_artifact::FILE_TYPES),
];

#[cfg(test)]
mod tests {
    use super::file_types::CATALOG_CENSUS;
    use super::TYPE_CATALOGS;

    #[test]
    fn every_census_type_has_exactly_one_owner() {
        assert_eq!(CATALOG_CENSUS.len(), 27);
        assert_eq!(TYPE_CATALOGS.len(), 27);
        assert!(TYPE_CATALOGS.iter().all(|(_, catalog)| catalog.len() == 1));
        for (file_type, _, _) in CATALOG_CENSUS {
            let owners = TYPE_CATALOGS
                .iter()
                .flat_map(|(_, catalog)| catalog.iter())
                .filter(|owned| *owned == file_type)
                .count();
            assert_eq!(owners, 1, "{file_type:?} must have exactly one catalog");
        }
    }
}
