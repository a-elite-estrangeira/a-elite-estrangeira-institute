try{
(() => {
  "use strict";
  const CONFIG = {"backoffGlobal":"__eliteBackoff","baseDelayMs":1000,"firstFrameGlobal":"__sla_first_frame","firstHeartbeatGlobal":"__sla_first_heartbeat","maxAttempt":5,"maxDelayMs":30000,"retryStatus":429};
  if (window[CONFIG.firstFrameGlobal] === undefined) {
    requestAnimationFrame(() => {
      if (window[CONFIG.firstFrameGlobal] === undefined) {
        window[CONFIG.firstFrameGlobal] = performance.now();
      }
    });
  }
  if (window[CONFIG.firstHeartbeatGlobal] === undefined) {
    window[CONFIG.firstHeartbeatGlobal] = performance.now();
  }
  window[CONFIG.backoffGlobal] = async (url, options = {}, attempt = 0) => {
    const response = await fetch(url, options);
    if (response.status !== CONFIG.retryStatus || attempt >= CONFIG.maxAttempt) return response;
    const retryAfter = Number(response.headers.get("retry-after")) || 0;
    const base = Math.min(CONFIG.maxDelayMs, CONFIG.baseDelayMs * 2 ** attempt);
    const wait = Math.max(retryAfter * 1000, base / 2 + Math.random() * (base / 2));
    await new Promise((resolve) => setTimeout(resolve, wait));
    return window[CONFIG.backoffGlobal](url, options, attempt + 1);
  };
})();

}catch(e){console.error('elite:SlaMarks',e)}
;
