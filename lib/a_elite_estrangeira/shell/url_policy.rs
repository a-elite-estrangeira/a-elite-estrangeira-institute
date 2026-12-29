use crate::shell::constants::*;

pub(crate) fn browser_url(message: &str) -> Option<String> {
    let url = message.trim();
    if !url.starts_with("http://") && !url.starts_with("https://") {
        return None;
    }
    let authority = url.split("://").nth(1)?.split(['/', '?', '#']).next()?;
    if authority.is_empty() || authority.contains('@') {
        return None;
    }
    let host = url_host(url)?;
    if host.is_empty() || host.chars().any(|c| c.is_whitespace() || (c as u32) < 0x20) {
        return None;
    }
    Some(url.to_string())
}

pub(crate) fn url_host(url: &str) -> Option<&str> {
    let after_scheme = url.split("://").nth(1)?;
    let host_port = after_scheme.split(['/', '?', '#']).next()?;
    let host = host_port.split(':').next()?;
    if host.is_empty() {
        None
    } else {
        Some(host)
    }
}

pub(crate) fn host_allowed(host: &str, initial_host: &str) -> bool {
    if initial_host.is_empty() {
        return false;
    }
    if host == initial_host {
        return true;
    }
    host.len() > initial_host.len() + 1
        && host.ends_with(initial_host)
        && host.as_bytes()[host.len() - initial_host.len() - 1] == b'.'
}

pub(crate) fn is_local_url(url: &str) -> bool {
    url == "about:blank"
        || url.starts_with("data:text/html")
        || url == decode(INITIAL_URL).as_str()
        || is_local_base(url, &decode(PHOENIX_URL))
        || is_local_base(url, &decode(LOOPBACK_URL))
}

fn is_local_base(url: &str, base: &str) -> bool {
    url.strip_prefix(base)
        .is_some_and(|rest| rest.is_empty() || rest.starts_with(['/', '?', '#']))
}
