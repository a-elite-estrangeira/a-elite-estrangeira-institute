use crate::shannon::hash_with_salt;
use serde::{Deserialize, Serialize};

#[derive(Debug, Default, Clone, Serialize, Deserialize, rustler::NifMap)]
pub struct LoginsJsonSummary {
    pub total_records: usize,
    pub active_records: usize,
    pub tombstone_records: usize,
    pub https_hostnames: usize,
    pub empty_form_submit_urls: usize,
    pub null_http_realms: usize,
    pub encrypted_username_present: usize,
    pub encrypted_password_present: usize,
    pub hostname_hashes: Vec<String>,
    pub guid_hashes: Vec<String>,
    pub has_vulnerable_passwords_list: bool,
    pub has_sync_block: bool,
}

const NEEDLES: [&[u8]; 11] = [
    b"\"hostname\"",
    b"\"deleted\":true",
    b"\"deleted\": true",
    b"\"hostname\":\"https://",
    b"\"hostname\": \"https://",
    b"\"formSubmitURL\":\"\"",
    b"\"formSubmitURL\": \"\"",
    b"\"httpRealm\":null",
    b"\"httpRealm\": null",
    b"\"encryptedUsername\"",
    b"\"encryptedPassword\"",
];
const HOSTNAME_VALUE_KEY: &[u8] = b"\"hostname\":\"";
const GUID_VALUE_KEY: &[u8] = b"\"guid\":\"";
const VULNERABLE_KEY: &[u8] = b"\"potentiallyVulnerablePasswords\"";
const SYNC_KEY: &[u8] = b"\"sync\"";

pub fn parse_logins_json(content: &str, salt: &str) -> LoginsJsonSummary {
    let bytes = content.as_bytes();
    let mut counts = [0usize; NEEDLES.len()];
    let mut needle_resume = [0usize; NEEDLES.len()];
    let mut hostname_resume = 0usize;
    let mut guid_resume = 0usize;
    let mut summary = LoginsJsonSummary::default();
    for pos in 0..bytes.len() {
        if bytes[pos] != b'"' {
            continue;
        }
        let rest = &bytes[pos..];
        for (index, needle) in NEEDLES.iter().enumerate() {
            if pos >= needle_resume[index] && rest.starts_with(needle) {
                counts[index] += 1;
                needle_resume[index] = pos + needle.len();
            }
        }
        if rest.starts_with(VULNERABLE_KEY) {
            summary.has_vulnerable_passwords_list = true;
        }
        if rest.starts_with(SYNC_KEY) {
            summary.has_sync_block = true;
        }
        if pos >= hostname_resume && rest.starts_with(HOSTNAME_VALUE_KEY) {
            let value_start = pos + HOSTNAME_VALUE_KEY.len();
            if let Some(end) = bytes[value_start..].iter().position(|byte| *byte == b'"') {
                let value = &content[value_start..value_start + end];
                summary.hostname_hashes.push(hash_with_salt(value, salt));
                hostname_resume = value_start + end;
            } else {
                hostname_resume = bytes.len();
            }
        }
        if pos >= guid_resume && rest.starts_with(GUID_VALUE_KEY) {
            let value_start = pos + GUID_VALUE_KEY.len();
            if let Some(end) = bytes[value_start..].iter().position(|byte| *byte == b'"') {
                let value = &content[value_start..value_start + end];
                summary.guid_hashes.push(hash_with_salt(value, salt));
                guid_resume = value_start + end;
            } else {
                guid_resume = bytes.len();
            }
        }
    }
    summary.tombstone_records = counts[1] + counts[2];
    summary.total_records = counts[0] + summary.tombstone_records;
    summary.active_records = summary.total_records.saturating_sub(summary.tombstone_records);
    summary.https_hostnames = counts[3] + counts[4];
    summary.empty_form_submit_urls = counts[5] + counts[6];
    summary.null_http_realms = counts[7] + counts[8];
    summary.encrypted_username_present = counts[9];
    summary.encrypted_password_present = counts[10];
    summary
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn single_pass_counts_and_extracts_every_marker() {
        let content = concat!(
            "{\"logins\":[",
            "{\"hostname\":\"https://a.example\",\"guid\":\"g1\",",
            "\"formSubmitURL\":\"\",\"httpRealm\":null,",
            "\"encryptedUsername\":\"x\",\"encryptedPassword\":\"y\"},",
            "{\"hostname\": \"https://b.example\", \"guid\":\"g2\",",
            "\"formSubmitURL\": \"\", \"httpRealm\": null},",
            "{\"deleted\":true},{\"deleted\": true}],",
            "\"potentiallyVulnerablePasswords\":[],\"sync\":{}}"
        );
        let summary = parse_logins_json(content, "salt");
        assert_eq!(summary.total_records, 4);
        assert_eq!(summary.tombstone_records, 2);
        assert_eq!(summary.active_records, 2);
        assert_eq!(summary.https_hostnames, 2);
        assert_eq!(summary.empty_form_submit_urls, 2);
        assert_eq!(summary.null_http_realms, 2);
        assert_eq!(summary.encrypted_username_present, 1);
        assert_eq!(summary.encrypted_password_present, 1);
        assert_eq!(summary.hostname_hashes.len(), 1);
        assert_eq!(summary.guid_hashes.len(), 2);
        assert!(summary.has_vulnerable_passwords_list);
        assert!(summary.has_sync_block);
    }

    #[test]
    fn overlapping_marker_text_is_not_double_counted() {
        let summary = parse_logins_json("\"sync\"sync\"", "salt");
        assert!(summary.has_sync_block);
        assert_eq!(summary.total_records, 0);
    }
}
