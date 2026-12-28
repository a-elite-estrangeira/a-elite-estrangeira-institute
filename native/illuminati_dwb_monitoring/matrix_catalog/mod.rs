pub mod file_types;

use file_types::FileType;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CatalogFunction {
    Session,
    Autofill,
    Browser,
    Domain,
    Account,
    Notice,
    Host,
    Matrix,
}

pub const TYPE_FUNCTIONS: &[(CatalogFunction, FileType)] = &[
    (CatalogFunction::Session, FileType::Cookies),
    (CatalogFunction::Session, FileType::CookieRestore),
    (CatalogFunction::Session, FileType::Credentials),
    (CatalogFunction::Session, FileType::LoginsJson),
    (CatalogFunction::Autofill, FileType::Autofill),
    (CatalogFunction::Browser, FileType::BrowserProfile),
    (CatalogFunction::Browser, FileType::History),
    (CatalogFunction::Browser, FileType::LevelDbStore),
    (CatalogFunction::Browser, FileType::JsonArtifact),
    (CatalogFunction::Domain, FileType::DomainDetect),
    (CatalogFunction::Account, FileType::AccountToken),
    (CatalogFunction::Account, FileType::RestoreToken),
    (CatalogFunction::Account, FileType::ClientTokens),
    (CatalogFunction::Account, FileType::MailArtifact),
    (CatalogFunction::Account, FileType::FtpArtifact),
    (CatalogFunction::Notice, FileType::Notice),
    (CatalogFunction::Host, FileType::HostTelemetry),
    (CatalogFunction::Host, FileType::AppArtifacts),
    (CatalogFunction::Host, FileType::DebugLog),
    (CatalogFunction::Host, FileType::Screenshot),
    (CatalogFunction::Host, FileType::GrabberArtifact),
    (CatalogFunction::Host, FileType::CheckerArtifact),
    (CatalogFunction::Host, FileType::VpnConfig),
    (CatalogFunction::Matrix, FileType::SourceMarker),
    (CatalogFunction::Matrix, FileType::ChannelImage),
    (CatalogFunction::Matrix, FileType::NumericId),
    (CatalogFunction::Matrix, FileType::TextArtifact),
];

#[cfg(test)]
mod tests {
    use super::file_types::CATALOG_CENSUS;
    use super::TYPE_FUNCTIONS;

    #[test]
    fn every_census_type_has_exactly_one_owner() {
        assert_eq!(CATALOG_CENSUS.len(), 27);
        assert_eq!(TYPE_FUNCTIONS.len(), 27);
        for (file_type, _, _) in CATALOG_CENSUS {
            let owners = TYPE_FUNCTIONS
                .iter()
                .filter(|(_, owned)| owned == file_type)
                .count();
            assert_eq!(owners, 1, "{file_type:?} must have exactly one function");
        }
    }
}
