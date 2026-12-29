document.addEventListener('DOMContentLoaded',function(){
try{
(function () {
  var openWidthClass = "w-[360px]";
  var closedWidthClass = "w-0";
  var apiUrl = window.location.protocol === "file:" ? "http://127.0.0.1:666/api/ask-ai" : "/api/ask-ai";
  var messages = [];
  var chats = [];
  var activeChatId = null;
  var activeMode = null;
  var activeModel = "muse";
  var missionEvent = null;
  var missionSavedTab = false;
  var isLoading = false;
  var isWaitingForResponse = false;
  var abortController = null;
  var activeRequestId = 0;
  var loadingFrameIndex = 0;
  var loadingTimer = null;
  var typingTimer = null;
  var typingLastFrameAt = 0;
  var typingFrameIntervalMs = 16;
  var loadingFrames = ["⠹", "⠼", "⠴", "⠦", "⠧", "⠇"];
  var overlayManager = window.UIOverlayManager;

  function normalize(text) {
    return (text || "").replace(/\s+/g, " ").trim();
  }

  function stripThinking(text) {
    return String(text || "")
      .replace(/<think[\s\S]*?<\/think>/gi, "")
      .replace(/<think[\s\S]*$/gi, "")
      .trim();
  }

  function stripEmojis(text) {
    return String(text || "").replace(/[\u203c-\u3299]|\p{Extended_Pictographic}/gu, "").trim();
  }

  function cleanAssistantContent(text) {
    return stripEmojis(stripThinking(text));
  }

  function escapeHtml(value) {
    return String(value || "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function renderInline(text) {
    var fragments = [];
    var html = escapeHtml(text)
      .replace(/&amp;lt;br\s*\/?&amp;gt;/gi, "<br>")
      .replace(/&lt;br\s*\/?&gt;/gi, "<br>");

    function preserve(fragment) {
      var token = "ASKAIFRAGMENT" + fragments.length + "END";
      fragments.push(fragment);
      return token;
    }

    html = html.replace(/!\[([^\]]*)\]\((https?:\/\/[^)\s]+|\/[^)\s]+)\)/g, function (_, alt, src) {
      return preserve(
        '<img class="ask-ai-course-image" src="' +
          escapeHtml(src) +
          '" alt="' +
          escapeHtml(alt) +
          '" loading="lazy">'
      );
    });

    html = html.replace(/\[([^\]]+)\]\((https?:\/\/[^)\s]+|\/[^)\s]+)\)/g, function (_, label, href) {
      return preserve(
        '<a class="link_link__hbWKh no-underline link_blend__JjXMT ask-ai-course-link" href="' +
          escapeHtml(href) +
          '">' +
          label +
          "</a>"
      );
    });

    html = html
      .replace(/(^|[\s(>])((?:\/academy\/)[a-z0-9][a-z0-9/_-]*)/gi, function (_, prefix, href) {
        return (
          prefix +
          preserve(
            '<a class="link_link__hbWKh no-underline link_blend__JjXMT ask-ai-course-link" href="' +
              escapeHtml(href) +
              '">' +
              escapeHtml(href) +
              "</a>"
          )
        );
      })
      .replace(/`([^`]+)`/g, function (_, code) {
        return preserve('<code style="font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:0.85em;background:var(--ds-gray-alpha-200);border-radius:4px;padding:0.1em 0.35em;overflow-wrap:anywhere">' + code + "</code>");
      })
      .replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>")
      .replace(/(^|[^*])\*([^*\n]+)\*/g, "$1<em>$2</em>");

    fragments.forEach(function (fragment, index) {
      html = html.replace("ASKAIFRAGMENT" + index + "END", fragment);
    });

    return html;
  }

  function renderMarkdown(text) {
    var lines = String(text || "").split(/\r?\n/);
    var html = [];
    var listType = null;
    var i = 0;
    var codeStyle = "font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px;line-height:1.55;background:var(--ds-gray-alpha-100);border:1px solid var(--ds-gray-alpha-200);border-radius:8px;padding:10px 12px;overflow-x:auto;white-space:pre;margin:0";

    function closeList() {
      if (listType) {
        html.push(listType === "ol" ? "</ol>" : "</ul>");
        listType = null;
      }
    }

    function isTableRow(line) {
      return /^\s*\|.*\|\s*$/.test(line);
    }

    function isTableSep(line) {
      return /^\s*\|[\s:|-]+\|\s*$/.test(line) && line.indexOf("-") !== -1;
    }

    function cells(line) {
      return line.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map(function (c) { return c.trim(); });
    }

    while (i < lines.length) {
      var line = lines[i];
      var trimmed = line.trim();

      if (/^```/.test(trimmed)) {
        closeList();
        var code = [];
        i += 1;
        while (i < lines.length && !/^```/.test(lines[i].trim())) {
          code.push(lines[i]);
          i += 1;
        }
        i += 1;
        html.push('<pre style="' + codeStyle + '"><code>' + escapeHtml(code.join("\n")) + "</code></pre>");
        continue;
      }

      if (!trimmed) {
        closeList();
        i += 1;
        continue;
      }

      if (/^(#{1,6})\s+/.test(trimmed)) {
        closeList();
        var level = trimmed.match(/^(#{1,6})\s+/)[1].length;
        var size = level <= 2 ? "text-lg" : "text-base";
        html.push('<h3 class="font-semibold ' + size + '">' + renderInline(trimmed.replace(/^#{1,6}\s+/, "")) + "</h3>");
        i += 1;
        continue;
      }

      if (/^(-{3,}|\*{3,}|_{3,})$/.test(trimmed)) {
        closeList();
        html.push('<hr style="border:none;border-top:1px solid var(--ds-gray-alpha-200);margin:4px 0">');
        i += 1;
        continue;
      }

      if (isTableRow(line) && i + 1 < lines.length && isTableSep(lines[i + 1])) {
        closeList();
        var head = cells(line);
        i += 2;
        var rows = [];
        while (i < lines.length && isTableRow(lines[i])) {
          rows.push(cells(lines[i]));
          i += 1;
        }
        html.push(
          '<div style="overflow-x:auto"><table style="border-collapse:collapse;font-size:13px">' +
          "<thead><tr>" + head.map(function (c) { return '<th style="text-align:left;padding:4px 10px 4px 0;border-bottom:1px solid var(--ds-gray-alpha-300)">' + renderInline(c) + "</th>"; }).join("") + "</tr></thead>" +
          "<tbody>" + rows.map(function (r) {
            return "<tr>" + r.map(function (c) { return '<td style="padding:4px 10px 4px 0;border-bottom:1px solid var(--ds-gray-alpha-200);vertical-align:top">' + renderInline(c) + "</td>"; }).join("") + "</tr>";
          }).join("") + "</tbody></table></div>"
        );
        continue;
      }

      if (/[\u251c\u2514\u2502]/.test(line)) {
        closeList();
        var tree = [];
        while (i < lines.length && (/[\u251c\u2514\u2502]/.test(lines[i]) || /^\s+\S/.test(lines[i]))) {
          tree.push(lines[i].replace(/\s+$/, ""));
          i += 1;
        }
        html.push('<pre style="' + codeStyle + '"><code>' + escapeHtml(tree.join("\n")) + "</code></pre>");
        continue;
      }

      if (/^>\s?/.test(trimmed)) {
        closeList();
        var quote = [];
        while (i < lines.length && /^>\s?/.test(lines[i].trim())) {
          quote.push(lines[i].trim().replace(/^>\s?/, ""));
          i += 1;
        }
        html.push('<blockquote style="border-left:3px solid var(--ds-gray-alpha-300);padding-left:10px;opacity:0.85">' + quote.map(function (q) { return '<p class="leading-6">' + renderInline(q) + "</p>"; }).join("") + "</blockquote>");
        continue;
      }

      var bullet = trimmed.match(/^[-*]\s+(.*)$/);
      var numbered = trimmed.match(/^\d+\.\s+(.*)$/);
      if (bullet || numbered) {
        var want = numbered ? "ol" : "ul";
        if (listType !== want) {
          closeList();
          html.push(want === "ol" ? '<ol class="list-decimal list-inside pl-2">' : '<ul class="list-disc list-inside pl-2">');
          listType = want;
        }
        html.push('<li class="my-1">' + renderInline((bullet || numbered)[1]) + "</li>");
        i += 1;
        continue;
      }

      closeList();
      var para = [trimmed];
      i += 1;
      while (i < lines.length && lines[i].trim() && !/^(#{1,6}\s|```|[-*]\s|\d+\.\s|>\s?)/.test(lines[i].trim()) && !/[\u251c\u2514\u2502]/.test(lines[i]) && !isTableRow(lines[i])) {
        para.push(lines[i].trim());
        i += 1;
      }
      html.push('<p class="leading-6" style="overflow-wrap:anywhere">' + para.map(renderInline).join("<br>") + "</p>");
    }

    closeList();
    return '<div class="space-y-4" style="white-space:normal">' + html.join("") + "</div>";
  }

