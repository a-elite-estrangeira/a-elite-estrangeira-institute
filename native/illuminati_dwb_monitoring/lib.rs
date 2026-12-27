pub mod app_artifacts;
pub mod autofill;
pub mod browser_profile;
pub mod convergence;
pub mod domain_detect;
#[path = "matrices/matrix_catalog/mod.rs"]
pub mod matrix_catalog;

pub mod google_accounts;
pub mod history;
pub mod information_txt;
pub mod logins_json;
pub mod netscape;
pub mod notice;
pub mod passwords_txt;
pub mod shannon;
pub mod taxonomy;

use app_artifacts::{inventory_app_artifacts, AppArtifactsSummary};
use autofill::{parse_autofill, AutofillSummary};
use browser_profile::{summarize_browser_artifact, BrowserProfileSummary};
use history::{parse_history, HistorySummary};
use convergence::{classify_matrix_family, detect_convergence, MatrixConvergence, MatrixFamily};
use logins_json::{parse_logins_json, LoginsJsonSummary};
use matrix_catalog::file_types::{classify_file_type, FileType};
use domain_detect::{parse_domain_detect, DomainDetectSummary};
use google_accounts::{parse_google_accounts, GoogleAccountsSummary};
use notice::{parse_notice, NoticeSummary};
use information_txt::{
    parse_information_txt, summarize_host_variant, HostTelemetry, HostVariantSummary,
};
use netscape::{parse_netscape_cookies, CookieRecord};
use passwords_txt::{
    parse_passwords_txt, parse_unique_passwords_txt, CredentialRecord, UniquePasswordRecord,
};
use shannon::calculate_shannon_entropy;

pub const MAX_CONTENT_BYTES: usize = 32 * 1024 * 1024;
pub const MAX_PATH_ENTRIES: usize = 262_144;

mod atoms {
    rustler::atoms! {
        content_too_large
    }
}

fn content_within_ceiling(len: usize) -> bool {
    len <= MAX_CONTENT_BYTES
}

fn paths_within_ceiling(entries: usize, total_bytes: usize) -> bool {
    entries <= MAX_PATH_ENTRIES && total_bytes <= MAX_CONTENT_BYTES
}

fn content_too_large() -> rustler::Error {
    rustler::Error::Term(Box::new(atoms::content_too_large()))
}

fn check_content(content: &str) -> rustler::NifResult<()> {
    if content_within_ceiling(content.len()) {
        Ok(())
    } else {
        Err(content_too_large())
    }
}

fn check_paths(paths: &[String]) -> rustler::NifResult<()> {
    let total: usize = paths.iter().map(|path| path.len()).sum();
    if paths_within_ceiling(paths.len(), total) {
        Ok(())
    } else {
        Err(content_too_large())
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn calculate_entropy_nif(input: String) -> rustler::NifResult<f64> {
    check_content(&input)?;
    Ok(calculate_shannon_entropy(&input))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_telemetry_file_nif(content: String) -> rustler::NifResult<HostTelemetry> {
    check_content(&content)?;
    Ok(parse_information_txt(&content))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_netscape_log_nif(
    content: String,
    salt: String,
) -> rustler::NifResult<Vec<CookieRecord>> {
    check_content(&content)?;
    check_content(&salt)?;
    Ok(parse_netscape_cookies(&content, &salt))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_passwords_log_nif(
    content: String,
    salt: String,
    corporate_domain: String,
) -> rustler::NifResult<Vec<CredentialRecord>> {
    check_content(&content)?;
    check_content(&salt)?;
    check_content(&corporate_domain)?;
    Ok(parse_passwords_txt(&content, &salt, &corporate_domain))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_unique_passwords_log_nif(
    content: String,
    salt: String,
) -> rustler::NifResult<Vec<UniquePasswordRecord>> {
    check_content(&content)?;
    check_content(&salt)?;
    Ok(parse_unique_passwords_txt(&content, &salt))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_domain_detect_nif(
    content: String,
    salt: String,
) -> rustler::NifResult<DomainDetectSummary> {
    check_content(&content)?;
    check_content(&salt)?;
    Ok(parse_domain_detect(&content, &salt))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_autofill_nif(
    content: String,
    salt: String,
    corporate_domain: String,
) -> rustler::NifResult<AutofillSummary> {
    check_content(&content)?;
    check_content(&salt)?;
    check_content(&corporate_domain)?;
    Ok(parse_autofill(&content, &salt, &corporate_domain))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_google_accounts_nif(
    content: String,
    salt: String,
) -> rustler::NifResult<GoogleAccountsSummary> {
    check_content(&content)?;
    check_content(&salt)?;
    Ok(parse_google_accounts(&content, &salt))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_notice_nif(content: String) -> rustler::NifResult<NoticeSummary> {
    check_content(&content)?;
    Ok(parse_notice(&content))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn detect_convergence_nif(
    paths: Vec<String>,
    salt: String,
) -> rustler::NifResult<MatrixConvergence> {
    check_paths(&paths)?;
    check_content(&salt)?;
    Ok(detect_convergence(&paths, &salt))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_logins_json_nif(
    content: String,
    salt: String,
) -> rustler::NifResult<LoginsJsonSummary> {
    check_content(&content)?;
    check_content(&salt)?;
    Ok(parse_logins_json(&content, &salt))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn classify_matrix_family_nif(
    subfolders: Vec<String>,
) -> rustler::NifResult<MatrixFamily> {
    check_paths(&subfolders)?;
    Ok(classify_matrix_family(&subfolders))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn summarize_browser_artifact_nif(
    category: String,
    content: String,
    salt: String,
) -> rustler::NifResult<BrowserProfileSummary> {
    check_content(&category)?;
    check_content(&content)?;
    check_content(&salt)?;
    let mut summary = BrowserProfileSummary::default();
    summarize_browser_artifact(&mut summary, &category, &content, &salt);
    Ok(summary)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn parse_history_nif(content: String, salt: String) -> rustler::NifResult<HistorySummary> {
    check_content(&content)?;
    check_content(&salt)?;
    Ok(parse_history(&content, &salt))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn inventory_app_artifacts_nif(
    paths: Vec<String>,
    sizes: Vec<u64>,
    salt: String,
) -> rustler::NifResult<AppArtifactsSummary> {
    check_paths(&paths)?;
    if sizes.len() > MAX_PATH_ENTRIES {
        return Err(content_too_large());
    }
    check_content(&salt)?;
    let entries: Vec<(String, u64)> = paths.into_iter().zip(sizes).collect();
    Ok(inventory_app_artifacts(&entries, &salt))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn summarize_host_variant_nif(
    file_name: String,
    content: String,
) -> rustler::NifResult<HostVariantSummary> {
    check_content(&file_name)?;
    check_content(&content)?;
    Ok(summarize_host_variant(&file_name, &content))
}

#[rustler::nif]
fn classify_file_type_nif(path: String) -> rustler::NifResult<FileType> {
    check_content(&path)?;
    Ok(classify_file_type(&path))
}

rustler::init!("Elixir.AEliteEstrangeira.Detection.NativeEngine");

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn content_ceiling_boundary() {
        assert!(content_within_ceiling(MAX_CONTENT_BYTES));
        assert!(!content_within_ceiling(MAX_CONTENT_BYTES + 1));
    }

    #[test]
    fn paths_ceiling_counts_entries_and_total_bytes() {
        assert!(paths_within_ceiling(2, 2));
        assert!(!paths_within_ceiling(MAX_PATH_ENTRIES + 1, 0));
        assert!(!paths_within_ceiling(1, MAX_CONTENT_BYTES + 1));
    }
}
