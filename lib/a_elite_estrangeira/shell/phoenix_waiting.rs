use std::time::{Duration, Instant};

use crate::shell::browser_event::BrowserEvent;
use crate::shell::constants::*;
use crate::shell::phoenix_process::phoenix_health_verified;
use crate::shell::shell_log::log;

pub(crate) fn local_shell_script(script: &str) -> String {
    format!(
        "if(window.location.hostname==='localhost'||window.location.hostname==='127.0.0.1'){{\n{script}\n}}"
    )
}

pub(crate) fn waiting_html(phoenix_url: &str) -> String {
    format!(
        r#"<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src {phoenix_url}">
<title>A Elite Estrangeira</title>
<style>html,body{{margin:0;height:100%;background:#000;color:#fff;font-family:sans-serif}}main{{height:100%;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:12px}}p{{margin:0;opacity:.75}}</style>
</head>
<body>
<main>
<h1>A Elite Estrangeira</h1>
<p id="waiting-status">Starting the local server...</p>
</main>
<script>
(function(){{
  var target = "{phoenix_url}";
  var swapped = false;
  function go(url) {{
    if (swapped) return;
    swapped = true;
    window.location.replace(url);
  }}
  window.__instituteMonitorResponse = function(message) {{
    if (message === "phoenix_down") {{
      document.getElementById("waiting-status").textContent =
        "The local server is not responding yet. Retrying...";
      return;
    }}
    if (typeof message === "string" && message.indexOf(target) === 0) go(message);
  }};
  function poll() {{
    if (swapped) return;
    fetch(target + "/api/v1/session/state", {{mode: "no-cors", cache: "no-store"}})
      .then(function() {{ go(target); }})
      .catch(function() {{ setTimeout(poll, 1000); }});
  }}
  poll();
}})();
</script>
</body>
</html>"#
    )
}

pub(crate) fn wait_for_phoenix_then_swap(
    proxy: tao::event_loop::EventLoopProxy<BrowserEvent>,
    request_id: String,
) {
    std::thread::spawn(move || {
        let started = Instant::now();
        let mut declared_down = false;
        loop {
            if phoenix_health_verified() {
                log("info", &decode(EVENT_PHOENIX_UP), &request_id);
                let _ = proxy.send_event(BrowserEvent::MonitorResponse(decode(PHOENIX_URL)));
                return;
            }
            if !declared_down && started.elapsed() >= Duration::from_secs(45) {
                declared_down = true;
                log("error", &decode(EVENT_PHOENIX_DOWN), &request_id);
                let _ =
                    proxy.send_event(BrowserEvent::MonitorResponse("phoenix_down".to_string()));
            }
            std::thread::sleep(if declared_down {
                Duration::from_secs(5)
            } else {
                Duration::from_secs(1)
            });
        }
    });
}
