try{
(function () {
  var openWidthClass = "w-[360px]";
  var closedWidthClass = "w-0";
  var apiUrl = window.location.protocol === "file:" ? "http://127.0.0.1:666/api/ask-ai" : "/api/ask-ai";
  var messages = [];
  var chats = [];
  var activeChatId = null;
  var activeMode = null;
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

  function getChatPanel() {
    return document.querySelector("[data-ask-ai-panel]");
  }

  function getAskButtons() {
    return Array.from(document.querySelectorAll('button[aria-label="Ask AI"]'));
  }

  function getLogContent(panel) {
    var log = panel.querySelector('[role="log"]');
    return log && log.querySelector(".p-4");
  }

  function getInput(panel) {
    return panel.querySelector('textarea[name="message"]');
  }

  function getInputBlock(panel) {
    var input = getInput(panel);
    return input && input.closest(".p-4");
  }

  function getBottomArea(panel) {
    var inputBlock = getInputBlock(panel);
    return inputBlock && inputBlock.parentElement;
  }

  function getSuggestionsArea(panel) {
    var bottomArea = getBottomArea(panel);
    return bottomArea && bottomArea.firstElementChild;
  }

  function getTip(panel) {
    var suggestionsArea = getSuggestionsArea(panel);
    return suggestionsArea && suggestionsArea.querySelector("p");
  }

  function getForm(panel) {
    var input = getInput(panel);
    return input && input.closest("form");
  }

  function getSubmitButton(panel) {
    var form = getForm(panel);
    return form && form.querySelector("button");
  }

  function getShareButton(panel) {
    return panel.querySelector("[data-share-chat]");
  }

  function getCourses() {
    var seen = {};
    return Array.from(document.querySelectorAll('main a[href^="/academy/"]'))
      .map(function (link) {
        var title = normalize(link.querySelector("h3") && link.querySelector("h3").textContent);
        var description = normalize(link.querySelector("p") && link.querySelector("p").textContent);
        var imageElement = link.querySelector("img");
        var image = imageElement && imageElement.getAttribute("src");
        var href = link.getAttribute("href");

        if (!title || !description || !href || seen[href]) {
          return null;
        }

        seen[href] = true;
        return {
          title: title,
          description: description,
          href: href,
          image: image || "/src/img/card-og/og.png",
        };
      })
      .filter(Boolean);
  }

  function setButtonsExpanded(isOpen) {
    getAskButtons().forEach(function (button) {
      button.setAttribute("aria-expanded", isOpen ? "true" : "false");
    });
  }

  function setHeaderLogoCompact(isCompact) {
    var logoText = document.querySelector("[data-logo-text]");

    if (logoText) {
      logoText.toggleAttribute("hidden", isCompact);
    }
  }

  function setActionButtonEnabled(button, enabled) {
    if (!button) {
      return;
    }

    button.disabled = !enabled;
    button.toggleAttribute("disabled", !enabled);
    button.classList.toggle("opacity-50", !enabled);
    button.classList.toggle("shadow-none", !enabled);
  }

  function applyPanelLayout(panel) {
    var shell = panel.firstElementChild && panel.firstElementChild.firstElementChild;
    var log = panel.querySelector('[role="log"]');
    var logViewport = panel.querySelector('[role="log"] > div');
    var bottomArea = getBottomArea(panel);
    var suggestionsArea = getSuggestionsArea(panel);
    var suggestionsViewport = suggestionsArea && suggestionsArea.querySelector("[data-radix-scroll-area-viewport]");
    var suggestionsRoot = suggestionsViewport && suggestionsViewport.parentElement;

    if (shell) {
      shell.style.display = "flex";
      shell.style.flexDirection = "column";
      shell.style.height = "100vh";
      shell.style.minHeight = "0";
    }

    if (log) {
      log.style.flex = "1 1 auto";
      log.style.minHeight = "0";
      log.style.whiteSpace = "normal";
    }

    if (logViewport) {
      logViewport.style.overflowY = "scroll";
      logViewport.style.scrollbarGutter = "stable";
      logViewport.style.overflowAnchor = "none";
    }

    if (bottomArea) {
      bottomArea.style.flex = "0 0 auto";
    }

    if (suggestionsArea) {
      suggestionsArea.style.flex = "0 0 auto";
    }

    if (suggestionsRoot) {
      suggestionsRoot.style.height = "auto";
      suggestionsRoot.style.overflow = "visible";
    }

    if (suggestionsViewport) {
      suggestionsViewport.style.height = "auto";
      suggestionsViewport.style.overflow = "visible";
    }
  }

  function isPanelOpen(panel) {
    return panel.classList.contains(openWidthClass);
  }

  function updateSubmitButton(panel) {
    var input = getInput(panel);
    var button = getSubmitButton(panel);
    var hasText = !!(input && /\S/.test(input.value));

    if (!button) {
      return;
    }

    if (isLoading) {
      button.disabled = false;
      button.removeAttribute("disabled");
      button.setAttribute("aria-label", "Stop generating");
      button.setAttribute("data-ai-stop", "true");
      button.setAttribute("data-prefix", "true");
      button.classList.remove("w-8", "p-0");
      button.innerHTML =
        '<span class="mr-0.5 min-w-5 shrink-0 flex items-center justify-center">' +
        '<svg class="h-4 w-4" data-testid="geist-icon" height="16" stroke-linejoin="round" viewBox="0 0 16 16" width="16" style="color: currentcolor;">' +
        '<path fill-rule="evenodd" clip-rule="evenodd" d="M14.5 8C14.5 11.5899 11.5899 14.5 8 14.5C4.41015 14.5 1.5 11.5899 1.5 8C1.5 4.41015 4.41015 1.5 8 1.5C11.5899 1.5 14.5 4.41015 14.5 8ZM16 8C16 12.4183 12.4183 16 8 16C3.58172 16 0 12.4183 0 8C0 3.58172 3.58172 0 8 0C12.4183 0 16 3.58172 16 8ZM10.5 5.5H5.5V10.5H10.5V5.5Z" fill="currentColor"></path>' +
        "</svg></span><span class=\"whitespace-nowrap inline-block px-1.5\">Stop</span>";
      return;
    }

    button.removeAttribute("data-ai-stop");
    button.setAttribute("aria-label", "Submit");
    button.setAttribute("data-prefix", "false");
    button.classList.add("h-8", "w-8", "p-0");
    button.disabled = !hasText;
    button.toggleAttribute("disabled", !hasText);
    button.innerHTML =
      '<span class="truncate px-1.5 inline-flex items-center justify-center shrink-0">' +
      '<svg class="h-4 w-4" data-testid="geist-icon" height="16" stroke-linejoin="round" viewBox="0 0 16 16" width="16" style="color: currentcolor;">' +
      '<path fill-rule="evenodd" clip-rule="evenodd" d="M8.70711 1.39644C8.31659 1.00592 7.68342 1.00592 7.2929 1.39644L2.21968 6.46966L1.68935 6.99999L2.75001 8.06065L3.28034 7.53032L7.25001 3.56065V14.25V15H8.75001V14.25V3.56065L12.7197 7.53032L13.25 8.06065L14.3107 6.99999L13.7803 6.46966L8.70711 1.39644Z" fill="currentColor"></path>' +
      "</svg></span>";
  }

  function updateCounter(panel) {
    var input = getInput(panel);

    if (input) {
      input.removeAttribute("maxlength");
    }

    panel.querySelectorAll('[aria-live="polite"]').forEach(function (counter) {
      counter.remove();
    });
  }

  function updateMode(panel) {
    var hasMessages = messages.length > 0 || isLoading;
    var suggestionsArea = getSuggestionsArea(panel);
    var tip = getTip(panel);

    if (suggestionsArea) {
      suggestionsArea.style.display = hasMessages ? "none" : "";
    }

    if (tip) {
      tip.style.display = hasMessages ? "none" : "";
    }

    setActionButtonEnabled(getShareButton(panel), messages.length > 0);
    updateCounter(panel);
    updateSubmitButton(panel);
  }

  function renderUserMessage(content) {
    return (
      '<div class="group flex w-full items-end justify-end gap-4 py-4 is-user [&amp;&gt;div]:max-w-[80%] mt-4">' +
      '<div class="relative flex flex-col gap-2 rounded-[12px] px-4 py-2 text-sm group-[.is-user]:bg-gray-1000 group-[.is-user]:dark:bg-gray-100 group-[.is-user]:text-white group-[.is-user]:dark:text-gray-1000">' +
      '<div class="is-user:dark"><div class="inline"><div class="size-full text-wrap inline"><div class="space-y-4">' +
      '<p class="leading-6" style="white-space:pre-wrap;overflow-wrap:anywhere">' + escapeHtml(content) + "</p>" +
      "</div></div></div></div>" +
      '<svg width="18" height="14" viewBox="0 0 18 14" class="absolute -bottom-[0.5px] right-[2.5px] translate-x-1/2 group-[.is-user]:fill-gray-1000 group-[.is-user]:dark:fill-gray-100">' +
      '<path d="M0.866025 8.80383L11.2583 0.803833C11.2583 0.803833 12.0621 9.5 17.2583 13.1961C12.0621 13.1961 0.866025 8.80383 0.866025 8.80383Z"></path>' +
      "</svg></div></div>"
    );
  }

  function renderAssistantMessage(content, actionsHtml, options) {
    var settings = options || {};
    var pending = settings.pending === true;
    var index = Number.isInteger(settings.index) ? settings.index : -1;
    var messageAttrs = index >= 0 ? ' data-ai-message-index="' + index + '"' : "";
    var bodyHtml = pending
      ? '<div data-ai-stream-text="true" class="space-y-4" style="line-height:1.5rem;overflow-wrap:anywhere"></div>'
      : renderMarkdown(content);

    return (
      '<div class="max-w-[95%] text-sm leading-relaxed"' + messageAttrs + (pending ? ' data-ai-pending="true"' : "") + '>' +
      '<div class="inline"><div class="size-full text-wrap inline" data-ai-assistant-content="true">' +
      bodyHtml +
      "</div></div>" +
      (pending ? "" : renderReferencedCourses(content)) +
      (pending ? "" : (actionsHtml || "")) +
      "</div>"
    );
  }

  function renderReferencedCourses(content) {
    var text = String(content || "");

    if (/!\[[^\]]*\]\((?:https?:\/\/[^)\s]+|\/[^)\s]+)\)/.test(text)) {
      return "";
    }

    var matches = getCourses().filter(function (course) {
      return text.indexOf(course.href) !== -1;
    });

    if (!matches.length) {
      return "";
    }

    return (
      '<div class="ask-ai-course-cards">' +
      matches
        .map(function (course) {
          return (
            '<a class="ask-ai-course-card" href="' +
            escapeHtml(course.href) +
            '" aria-label="Abrir curso ' +
            escapeHtml(course.title) +
            '">' +
            '<img src="' +
            escapeHtml(course.image) +
            '" alt="" loading="lazy">' +
            '<span><strong>' +
            escapeHtml(course.title) +
            '</strong><small>' +
            escapeHtml(course.description) +
            "</small></span></a>"
          );
        })
        .join("") +
      "</div>"
    );
  }

  function renderResponseActions(index) {
    var buttonClass =
      "outline-none m-0 border-0 align-baseline no-underline group/trigger relative cursor-pointer select-none transform translate-z-0 flex text-[var(--themed-fg,_var(--ds-background-100))] font-medium !px-(--geist-gap-half) max-w-full items-center justify-center transition-[border-color, background,color,transform,box-shadow] duration-[150ms] ease-in-out data-[focus]:transition-none data-[focus]:shadow-[var(--ds-focus-ring)] [&_svg]:shrink-0 disabled:cursor-not-allowed aria-disabled:cursor-not-allowed disabled:text-[var(--ds-gray-700)] disabled:bg-[var(--ds-gray-100)] aria-disabled:text-[var(--ds-gray-700)] aria-disabled:bg-[var(--ds-gray-100)] disabled:![--themed-border:_var(--ds-gray-400)] [--x-padding:6px] [--height:32px] geist-new-themed geist-new-tertiary geist-new-tertiary-fill rounded-md bg-transparent [--themed-border:_transparent] [--themed-hover-bg:_var(--ds-gray-alpha-200)] [--lighten-color:_rgba(255,_255,_255,_0.8)] data-hover:![--themed-border:_var(--ds-gray-alpha-200)] p-0 w-[var(--geist-form-small-height)] h-[32px] text-(length:--geist-form-small-font) [--spinner-size:16px] data-hover:bg-[var(--themed-hover-bg,_hsl(0,_0%,_22%))] dark-theme:data-hover:bg-[var(--themed-hover-bg,_hsl(0,_0%,_80%))] data-hover:[--themed-border:var(--themed-hover-bg,_var(--ds-gray-200))] data-hover:disabled:bg-[var(--ds-gray-100)] !text-gray-800";

    return (
      '<div class="mt-1 flex items-center -gap-0.5" data-ai-actions="' + index + '">' +
      '<div class="flex items-center gap-0.5">' +
      '<button type="button" aria-label="Thumb up" class="' + buttonClass + '" data-ai-feedback="up">' +
      '<span class="truncate px-1.5 inline-flex items-center justify-center shrink-0">' +
      '<svg data-testid="geist-icon" height="16" stroke-linejoin="round" viewBox="0 0 16 16" width="16" style="width: 16px; height: 16px; color: currentcolor;">' +
      '<path fill-rule="evenodd" clip-rule="evenodd" d="M6.89531 2.23972C6.72984 2.12153 6.5 2.23981 6.5 2.44315V5.25001C6.5 6.21651 5.7165 7.00001 4.75 7.00001H2.5V13.5H12.1884C12.762 13.5 13.262 13.1096 13.4011 12.5532L14.4011 8.55318C14.5984 7.76425 14.0017 7.00001 13.1884 7.00001H9.25H8.5V6.25001V3.51458C8.5 3.43384 8.46101 3.35807 8.39531 3.31114L6.89531 2.23972ZM5 2.44315C5 1.01975 6.6089 0.191779 7.76717 1.01912L9.26717 2.09054C9.72706 2.41904 10 2.94941 10 3.51458V5.50001H13.1884C14.9775 5.50001 16.2903 7.18133 15.8563 8.91698L14.8563 12.917C14.5503 14.1412 13.4503 15 12.1884 15H1.75H1V14.25V6.25001V5.50001H1.75H4.75C4.88807 5.50001 5 5.38808 5 5.25001V2.44315Z" fill="currentColor"></path>' +
      "</svg></span></button>" +
      '<button type="button" aria-label="Thumb down" class="' + buttonClass + '" data-ai-feedback="down">' +
      '<span class="truncate px-1.5 inline-flex items-center justify-center shrink-0">' +
      '<svg data-testid="geist-icon" height="16" stroke-linejoin="round" viewBox="0 0 16 16" width="16" style="width: 16px; height: 16px; color: currentcolor;">' +
      '<path fill-rule="evenodd" clip-rule="evenodd" d="M6.89531 13.7603C6.72984 13.8785 6.5 13.7602 6.5 13.5569V10.75C6.5 9.7835 5.7165 9 4.75 9H2.5V2.5H12.1884C12.762 2.5 13.262 2.89037 13.4011 3.44683L14.4011 7.44683C14.5984 8.23576 14.0017 9 13.1884 9H9.25H8.5V9.75V12.4854C8.5 12.5662 8.46101 12.6419 8.39531 12.6889L6.89531 13.7603ZM5 13.5569C5 14.9803 6.6089 15.8082 7.76717 14.9809L9.26717 13.9095C9.72706 13.581 10 13.0506 10 12.4854V10.5H13.1884C14.9775 10.5 16.2903 8.81868 15.8563 7.08303L14.8563 3.08303C14.5503 1.85882 13.4503 1 12.1884 1H1.75H1V1.75V9.75V10.5H1.75H4.75C4.88807 10.5 5 10.6119 5 10.75V13.5569Z" fill="currentColor"></path>' +
      "</svg></span></button></div>" +
      '<button type="button" aria-label="Copy chat as markdown" data-testid="copy/button" title="Copy conversation as markdown" class="' + buttonClass + '" data-copy-message-index="' + index + '">' +
      '<span class="truncate px-1.5 inline-flex items-center justify-center shrink-0">' +
      '<div class="relative size-4"><div class="absolute transition-all duration-200 ease-in-out opacity-0 scale-50">' +
      '<svg viewBox="0 0 16 16" height="16" width="16" data-slot="geist-icon" style="color: currentcolor;">' +
      '<path fill="currentColor" fill-rule="evenodd" d="m15.56 4-.53.53-8.8 8.8c-.68.68-1.78.68-2.47 0l.53-.54-.53.53-2.79-2.79L.44 10 1.5 8.94l.53.53 2.8 2.8c.1.09.25.09.35 0l8.79-8.8.53-.53z" clip-rule="evenodd"></path>' +
      '</svg></div><div class="absolute transition-all duration-200 ease-in-out opacity-100 scale-100">' +
      '<svg viewBox="0 0 16 16" height="16" width="16" data-slot="geist-icon" style="color: currentcolor;">' +
      '<path fill="currentColor" fill-rule="evenodd" d="M8.25 2c.14 0 .25.11.25.25V3H10v-.75C10 1.28 9.22.5 8.25.5h-5.5C1.78.5 1 1.28 1 2.25v7.5c0 .97.78 1.75 1.75 1.75H4.5V10H2.75a.25.25 0 0 1-.25-.25v-7.5c0-.14.11-.25.25-.25zm5 4c.14 0 .25.11.25.25v7.5q-.02.23-.25.25h-5.5a.25.25 0 0 1-.25-.25v-7.5c0-.14.11-.25.25-.25zm0 9.5c.97 0 1.75-.78 1.75-1.75v-7.5c0-.97-.78-1.75-1.75-1.75h-5.5C6.78 4.5 6 5.28 6 6.25v7.5c0 .97.78 1.75 1.75 1.75z" clip-rule="evenodd"></path>' +
      "</svg></div></div></span></button></div>"
    );
  }

  function renderAssistantMessageFromState(message, index) {
    return renderAssistantMessage(
      message.content,
      !message.pending && message.content ? renderResponseActions(index) : "",
      { pending: message.pending === true, index: index }
    );
  }

  var MODE_LABELS = {
    "training mode": "training",
    "power training mode": "power-training",
    "farming mode": "farming",
    "boss raid mode": "boss-raid",
    "arena mode": "arena",
    "guild mode": "guild",
    "party mode": "party",
    "defense mode": "defense",
    "recovery mode": "recovery",
    "mission mode": "mission"
  };

  var surfaceContextCache = null;
  var surfaceContextKey = "";
  var surfaceContextDirty = true;
  var surfaceContextObserver = null;

  function watchSurfaceContext() {
    if (surfaceContextObserver || !document.documentElement) return;
    var counted = "a, button, form, img, li, ol, option, progress, select, table, tbody, td, textarea, th, tr, ul, input, [role]";
    surfaceContextObserver = new MutationObserver(function (mutations) {
      if (surfaceContextDirty) return;
      for (var i = 0; i < mutations.length; i++) {
        var mutation = mutations[i];
        var target = mutation.target;
        if (target && target.nodeType === 1 && target.closest && target.closest("[data-ask-ai-panel]")) continue;
        var nodes = Array.from(mutation.addedNodes || []).concat(Array.from(mutation.removedNodes || []));
        for (var j = 0; j < nodes.length; j++) {
          var node = nodes[j];
          if (node && node.nodeType === 1 &&
              ((node.matches && node.matches(counted)) || (node.querySelector && node.querySelector(counted)))) {
            surfaceContextDirty = true;
            return;
          }
        }
      }
    });
    surfaceContextObserver.observe(document.documentElement, { childList: true, subtree: true });
  }

  function surfaceContext(fresh) {
    var panel = document.querySelector("[data-ask-ai-panel]");
    var path = location.pathname || "/";
    var surface = "institute";
    if (panel && panel.classList.contains("telegram-mode")) {
      surface = "telegram";
    } else if (panel && panel.classList.contains("cookie-mode")) {
      surface = "cookie";
    } else if (panel && panel.classList.contains("book-mode")) {
      surface = "book";
    } else if (path.indexOf("mission-control") !== -1) {
      surface = "mission-control";
    } else if (path.indexOf("bhv-telegram") !== -1) {
      surface = "bhv-telegram";
    } else if (path.indexOf("dwb") !== -1) {
      surface = "dwb";
    } else if (path.indexOf("career") !== -1) {
      surface = "career";
    } else if (path.indexOf("lvt") !== -1) {
      surface = "lvt";
    }

    var panelOpen = !!(panel && panel.getAttribute("aria-hidden") === "false");
    var museLoaded = !!document.querySelector("#muse-internal");
    var cacheKey = [surface, path, document.title || "", panelOpen ? "open" : "closed", museLoaded ? "loaded" : "none"].join("|");
    watchSurfaceContext();
    if (!fresh && !surfaceContextDirty && surfaceContextCache && surfaceContextKey === cacheKey) {
      return surfaceContextCache;
    }

    var htmlRoles = { a: "link", button: "button", form: "form", img: "picture", li: "listitem", ol: "list", option: "listitem", progress: "progressbar", select: "combobox", table: "table", tbody: "container", td: "cell", textarea: "text", th: "column", tr: "row", ul: "list" };
    var inputRoles = { button: "button", checkbox: "checkbox", date: "datetime", "datetime-local": "datetime", image: "picture", month: "datetime", number: "numberpicker", radio: "radiobutton", range: "slider", submit: "button", text: "text", time: "datetime", week: "datetime" };
    var ariaRoles = { button: "button", link: "link", checkbox: "checkbox", radio: "radiobutton", combobox: "combobox", listbox: "combobox", menu: "contextmenu", menubar: "menubar", menuitem: "menuitem", tab: "tabpage", tablist: "tabpagelist", tree: "tree", treeitem: "treeiem", grid: "table", row: "row", cell: "cell", columnheader: "column", slider: "slider", progressbar: "progressbar", tooltip: "tooltip", toolbar: "toolbar", separator: "separator", scrollbar: "scrollbar", img: "picture", textbox: "text", spinbutton: "numberpicker", switch: "checkbox", dialog: "form", status: "statusbar", list: "list", listitem: "listitem" };
    var counts = {};
    ["button", "cell", "checkbox", "column", "combobox", "container", "contextmenu", "datetime", "desktop", "form", "grip", "host", "indicator", "link", "list", "listitem", "menubar", "menuitem", "numberpicker", "picture", "progressbar", "radiobutton", "row", "scrollbar", "separator", "slider", "statusbar", "table", "tabpage", "tabpagelist", "text", "tittlebar", "toolbar", "tooltip", "tree", "treeiem", "element"].forEach(function (role) { counts[role] = 0; });
    var all = document.querySelectorAll("*");
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      var tag = (el.tagName || "").toLowerCase();
      var role = null;
      var explicit = el.getAttribute && el.getAttribute("role");
      if (explicit && ariaRoles[explicit]) {
        role = ariaRoles[explicit];
      } else if (tag === "input") {
        role = inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
      } else if (htmlRoles[tag]) {
        role = htmlRoles[tag];
      }
      if (role && counts[role] !== undefined) {
        counts[role] += 1;
      }
    }
    var types = Object.keys(counts).filter(function (key) { return counts[key] > 0; }).length;
    var total = Object.keys(counts).reduce(function (sum, key) { return sum + counts[key]; }, 0);

    surfaceContextCache = {
      surface: surface,
      path: path,
      title: document.title || "",
      panelOpen: panelOpen,
      museLoaded: museLoaded,
      elementTypes: types,
      elements: total,
      counts: counts
    };
    surfaceContextKey = cacheKey;
    surfaceContextDirty = false;
    return surfaceContextCache;
  }

  function renderSpyReport() {
    var ctx = surfaceContext(true);
    var rows = Object.keys(ctx.counts).filter(function (role) {
      return ctx.counts[role] > 0;
    }).sort(function (a, b) {
      return ctx.counts[b] - ctx.counts[a];
    }).map(function (role) {
      return role + ": " + ctx.counts[role];
    }).join("\n");

    var actionable = ctx.counts.button + ctx.counts.link + ctx.counts.text + ctx.counts.combobox + ctx.counts.checkbox + ctx.counts.radiobutton + ctx.counts.menuitem + ctx.counts.tabpage;
    var inputs = ctx.counts.text + ctx.counts.combobox + ctx.counts.checkbox + ctx.counts.radiobutton + ctx.counts.numberpicker;
    var check = actionable > 0
      ? "Check: collection has actionable elements, ready to analyze."
      : "Check: no actionable elements collected, do not analyze yet.";

    return (
      "Spy report. Surface: " + ctx.surface + " (" + ctx.path + ").\n" +
      "Title: " + ctx.title + "\n" +
      "Elements: " + ctx.elements + " in " + ctx.elementTypes + " types.\n" +
      rows + "\n" +
      "Processed: " + actionable + " actionable, " + inputs + " inputs, panel " + (ctx.panelOpen ? "open" : "closed") + ", internal surface " + (ctx.museLoaded ? "loaded" : "not loaded") + ".\n" +
      check
    );
  }

  function modeOf(text) {
    var found = MODE_LABELS[String(text || "").trim().toLowerCase()];
    if (found) activeMode = found;
    return activeMode || undefined;
  }


  var DOWNLOADS_SURFACE_EVENT = {
    objective: "Downloads cycle: create text document, rename 3 times",
    known: "Downloads folder on this machine",
    toDiscover: "Whether create and the 3 renames complete",
    marker: "[CONTINUE]",
    maxCycles: 6,
    surface: [
      { action: "open_folder", folder: "Downloads" },
      { action: "create_text_document", name: "New Text Document.txt" },
      { action: "rename", from: "current", to: "event-1.txt" },
      { action: "rename", from: "current", to: "event-2.txt" },
      { action: "rename", from: "current", to: "event-final.txt" },
      { action: "close_window" }
    ]
  };

  var RESUME_SURFACE_EVENT = {
    objective: "Swap resume: select PDFs, drag-and-drop on the external page, save and verify each ring",
    known: "Signed-in profile, generated full and lean resume PDFs, internal file explorer",
    toDiscover: "Whether each drop lands, saves and verifies in the modal",
    marker: "[CONTINUE]",
    maxCycles: 4,
    surface: [
      { action: "select_resume", variant: "full" },
      { action: "drop_resume", variant: "full" },
      { action: "select_resume", variant: "lean" },
      { action: "drop_resume", variant: "lean" }
    ]
  };

  var JOB_SEARCH_SURFACE_EVENT = {
    objective: "Job search: configure filters, search, collect and apply to verified Easy Apply jobs",
    known: "Signed-in profile, resume profile Elixir/Phoenix, Rust, surface automation, security, detection, SIEM, technical leadership, remote preferred, saved resume attached",
    toDiscover: "Which matching jobs are open and which Easy Apply applications send with confirmation",
    marker: "[CONTINUE]",
    maxCycles: 4,
    surface: [
      { action: "configure_job_filters" },
      { action: "search_jobs" },
      { action: "collect_jobs" },
      { action: "apply_jobs" }
    ]
  };

  function seedSurfaceEvent(saved) {
    try {
      [DOWNLOADS_SURFACE_EVENT, RESUME_SURFACE_EVENT, JOB_SEARCH_SURFACE_EVENT].forEach(function (seed) {
        var key = "mission-events-seeded-" + seed.objective;
        if (localStorage.getItem(key)) return;
        localStorage.setItem(key, "1");
        var exists = saved.some(function (item) {
          return item.objective === seed.objective;
        });
        if (!exists) saved = saved.concat([seed]);
      });
      localStorage.setItem("mission-events", JSON.stringify(saved.slice(0, 20)));
    } catch (e) {}
    return saved;
  }

  function declaredPlanning(value) {
    return value || "not declared";
  }

  function planningText(known, toDiscover) {
    return "Known: " + declaredPlanning(known) + ". To discover: " + declaredPlanning(toDiscover);
  }


  function skeletonAction(payload) {
    try {
      fetch("/api/v1/skeleton/actions", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload)
      }).catch(function () {});
    } catch (e) {}
  }

  function syncHookDefinitions() {
    try {
      fetch("/api/v1/skeleton")
        .then(function (response) { return response.json(); })
        .then(function (data) {
          if (!data || !Array.isArray(data.hooks)) return;
          var saved = savedMissionEvents();
          var known = {};
          saved.forEach(function (item) { known[item.objective] = true; });
          data.hooks.forEach(function (item) {
            if (item && item.objective && !known[item.objective]) saved.push(item);
          });
          try {
            localStorage.setItem("mission-events", JSON.stringify(saved.slice(0, 20)));
          } catch (e) {}
          if (data.hook_state && data.hook_state.objective) {
            try {
              localStorage.setItem("mission-event-live", JSON.stringify(data.hook_state));
            } catch (e) {}
          }
        })
        .catch(function () {});
    } catch (e) {}
  }

  function savedMissionEvents() {
    try {
      var parsed = JSON.parse(localStorage.getItem("mission-events") || "[]");
      return seedSurfaceEvent(Array.isArray(parsed) ? parsed : []);
    } catch (e) {
      return [];
    }
  }

  function saveMissionEvent() {
    if (!missionEvent) {
      return;
    }

    var saved = savedMissionEvents().filter(function (item) {
      return item.objective !== missionEvent.objective;
    });
    var entry = {
      objective: missionEvent.objective,
      known: missionEvent.known || "",
      toDiscover: missionEvent.toDiscover || "",
      marker: missionEvent.marker,
      maxCycles: missionEvent.maxCycles
    };
    if (missionEvent.surface) entry.surface = missionEvent.surface;
    saved.unshift(entry);
    try {
      localStorage.setItem("mission-events", JSON.stringify(saved.slice(0, 20)));
    } catch (e) {}
    skeletonAction({ action: "save_hook", event: entry });
  }

  function renderSavedMissionEvents() {
    if (!missionSavedTab || missionEvent) {
      return "";
    }

    var saved = savedMissionEvents();
    if (!saved.length) {
      return "";
    }

    var rows = saved.map(function (item, index) {
      return (
        '<div class="flex items-center gap-2 py-1" data-mission-saved="' + index + '">' +
        '<span class="flex-1 truncate">' + escapeHtml(item.objective) +
        " · Known: " + escapeHtml(declaredPlanning(item.known)) +
        " · To discover: " + escapeHtml(declaredPlanning(item.toDiscover)) + "</span>" +
        '<button type="button" data-mission-run="' + index + '" class="border rounded px-2 py-0.5">Run</button>' +
        '<button type="button" data-mission-edit="' + index + '" class="border rounded px-2 py-0.5">Edit</button>' +
        '<button type="button" data-mission-delete="' + index + '" class="border rounded px-2 py-0.5">Delete</button>' +
        "</div>"
      );
    }).join("");

    return (
      '<div class="max-w-[95%] text-sm leading-relaxed" data-mission-saved-list="true">' +
      '<div class="pt-2"><div class="font-semibold">Saved events</div>' + rows + "</div></div>"
    );
  }

  function renderMissionSetup() {
    if (activeMode !== "mission" || missionEvent) {
      return "";
    }

    return (
      '<div class="max-w-[95%] text-sm leading-relaxed" data-mission-setup="true">' +
      '<div class="pt-2 space-y-2">' +
      '<div class="font-semibold">Event setup</div>' +
      '<label class="block">Objective <input data-mission-objective type="text" class="w-full border rounded px-2 py-1" /></label>' +
      '<label class="block">Known <input data-mission-known type="text" class="w-full border rounded px-2 py-1" /></label>' +
      '<label class="block">To discover <input data-mission-to-discover type="text" class="w-full border rounded px-2 py-1" /></label>' +
      '<label class="block">Marker <input data-mission-marker type="text" class="w-full border rounded px-2 py-1" /></label>' +
      '<label class="block">Max cycles <input data-mission-max-cycles type="number" class="w-full border rounded px-2 py-1" /></label>' +
      '<div class="flex gap-2">' +
      '<button type="button" data-mission-arm class="border rounded px-3 py-1">Arm and send</button>' +
      '<button type="button" data-mission-stop class="border rounded px-3 py-1">Stop</button>' +
      "</div></div></div>"
    );
  }

  function renderMissionStatus() {
    if (!missionEvent) {
      return "";
    }

    return (
      '<div class="max-w-[95%] text-sm leading-relaxed" data-mission-status="true">' +
      '<div class="pt-2">Event ' + missionEvent.step + " armed. Step " + missionEvent.step + "/" + missionEvent.maxCycles +
      " · " + missionEvent.state + (missionEvent.retries ? " (retry " + missionEvent.retries + "/" + MISSION_MAX_RETRIES + ")" : "") + ". Objective: " + escapeHtml(missionEvent.objective) +
      ". Known: " + escapeHtml(declaredPlanning(missionEvent.known)) +
      ". To discover: " + escapeHtml(declaredPlanning(missionEvent.toDiscover)) + "</div></div>"
    );
  }

  var MISSION_WATCHDOG_MS = 90000;
  var MISSION_MAX_RETRIES = 5;
  var missionWatchdogTimer = null;

  function persistMissionEvent() {
    try {
      if (missionEvent && missionEvent.state === "waiting response") {
        localStorage.setItem("mission-event-live", JSON.stringify(missionEvent));
        skeletonAction({ action: "save_hook_state", state: missionEvent });
      } else {
        localStorage.removeItem("mission-event-live");
        skeletonAction({ action: "save_hook_state", state: null });
      }
    } catch (e) {}
  }

  function restoreMissionEvent() {
    try {
      var raw = localStorage.getItem("mission-event-live");
      if (!raw) return;
      var saved = JSON.parse(raw);
      if (saved && saved.objective && saved.marker && saved.maxCycles > 0 && saved.step <= saved.maxCycles) {
        missionEvent = saved;
        missionEvent.state = "waiting response";
        activeMode = "mission";
        var panel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
        if (panel) {
          renderMessages(panel);
          sendMissionStep(panel);
        }
      }
    } catch (e) {}
  }

  function disseminateMissionEvent(outcome) {
    if (!missionEvent) {
      return;
    }

    var summary =
      "Event " + outcome + ". Objective: " + missionEvent.objective +
      ". Step " + missionEvent.step + "/" + missionEvent.maxCycles +
      ". " + planningText(missionEvent.known, missionEvent.toDiscover) +
      (missionEvent.draft ? ". Last draft: " + missionEvent.draft : "") +
      ".\nNext question: set a new objective in Event setup.";

    missionEvent = null;
    clearMissionWatchdog();
    persistMissionEvent();
    appendAssistantMessage(summary);
  }

  function clearMissionWatchdog() {
    if (missionWatchdogTimer) {
      clearTimeout(missionWatchdogTimer);
      missionWatchdogTimer = null;
    }
  }

  function armMissionWatchdog() {
    clearMissionWatchdog();
    if (!missionEvent || missionEvent.state !== "waiting response") return;
    missionWatchdogTimer = setTimeout(function () {
      // surface steps run on the operator and can take minutes
      if (!missionEvent || missionEvent.state !== "waiting response") return;
      missionEvent.retries = (missionEvent.retries || 0) + 1;
      if (missionEvent.retries > MISSION_MAX_RETRIES) {
        missionEvent.state = "blocked";
        disseminateMissionEvent("blocked, no response after " + MISSION_MAX_RETRIES + " retries");
        var blockedPanel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
        if (blockedPanel) renderMessages(blockedPanel);
        return;
      }
      missionEvent.state = "recovering";
      persistMissionEvent();
      var panel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
      if (panel) {
        renderMessages(panel);
        missionEvent.state = "waiting response";
        sendMissionStep(panel);
      }
    }, missionEvent.surface ? 660000 : MISSION_WATCHDOG_MS);
  }

  function armMissionEvent(panel) {
    var objective = panel.querySelector("[data-mission-objective]");
    var known = panel.querySelector("[data-mission-known]");
    var toDiscover = panel.querySelector("[data-mission-to-discover]");
    var marker = panel.querySelector("[data-mission-marker]");
    var maxCycles = panel.querySelector("[data-mission-max-cycles]");
    var objectiveValue = objective ? objective.value.trim() : "";
    var markerValue = marker ? marker.value.trim() : "";
    var maxCyclesValue = maxCycles ? parseInt(maxCycles.value, 10) : NaN;

    if (!objectiveValue || !markerValue || !(maxCyclesValue > 0)) {
      return;
    }

    var resumeObjective = /resume|curriculo|curr\u00edculo/i.test(objectiveValue) &&
      /swap|trocar|drop|upload|anexar/i.test(objectiveValue);
    var jobObjective = /job search|search jobs|apply to|vagas/i.test(objectiveValue) &&
      /easy apply|configure filters|collect/i.test(objectiveValue);
    missionEvent = {
      objective: objectiveValue,
      known: known ? known.value.trim() : "",
      toDiscover: toDiscover ? toDiscover.value.trim() : "",
      marker: markerValue,
      maxCycles: resumeObjective ? RESUME_SURFACE_EVENT.surface.length :
        (jobObjective ? JOB_SEARCH_SURFACE_EVENT.surface.length : maxCyclesValue),
      step: 1,
      state: "waiting response",
      draft: null,
      retries: 0
    };
    if (resumeObjective) missionEvent.surface = RESUME_SURFACE_EVENT.surface;
    if (jobObjective) missionEvent.surface = JOB_SEARCH_SURFACE_EVENT.surface;
    saveMissionEvent();
    missionSavedTab = false;
    renderMessages(panel);
    sendMissionStep(panel);
  }

  function advanceMissionEvent(text) {
    if (missionEvent && missionEvent.surface) {
      return;
    }

    if (missionEvent && missionEvent.state === "waiting response" && String(text || "").indexOf("Mission Mode event. Objective: " + missionEvent.objective) === 0) {
      var selfPanel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
      var selfText = "Pong. Step " + missionEvent.step + "/" + missionEvent.maxCycles + " done.";
      if (missionEvent.step < missionEvent.maxCycles) {
        selfText += "\n[DRAFT] next step\n" + missionEvent.marker;
      }
      if (selfPanel) {
        appendAssistantMessage(selfText);
      }
      return;
    }

    if (!missionEvent || missionEvent.state !== "waiting response") {
      return;
    }

    var content = String(text || "");

    if (content.indexOf("[BLOCK]") !== -1) {
      missionEvent.state = "blocked";
      disseminateMissionEvent("blocked");
      return;
    }

    var draft = content.match(/\[DRAFT\]([\s\S]*?)\[\/DRAFT\]/);
    missionEvent.draft = draft ? draft[1].trim() : null;

    if (content.indexOf(missionEvent.marker) !== -1 && missionEvent.step < missionEvent.maxCycles) {
      missionEvent.step += 1;
      missionEvent.retries = 0;
      missionEvent.state = "waiting response";
      var panel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
      if (panel) {
        sendMissionStep(panel);
      }
    } else {
      missionEvent.state = "closed";
      disseminateMissionEvent("closed");
    }
  }

  function runMissionSurfaceStep(panel) {
    var step = missionEvent.surface[missionEvent.step - 1];
    if (!step) {
      missionEvent.state = "closed";
      disseminateMissionEvent("closed");
      renderMessages(panel);
      return;
    }
    appendAssistantMessage(
      "Mission step " + missionEvent.step + "/" + missionEvent.maxCycles +
      ": " + step.action + (step.variant ? " (" + step.variant + ")" : "") +
      ". Objective: " + missionEvent.objective + ". " +
      planningText(missionEvent.known, missionEvent.toDiscover) + "."
    );
    persistMissionEvent();
    armMissionWatchdog();
    var url = apiUrl.replace("/api/ask-ai", "/api/surface-events/run");
    fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ steps: [step] })
    }).then(function (response) {
      return response.json();
    }).then(function (report) {
      if (!missionEvent) return;
      var detail = (report.steps && report.steps[0] && report.steps[0].detail) ||
        report.final || report.error || "";
      if (!report.ok) {
        missionEvent.state = "blocked";
        appendAssistantMessage("[BLOCK] Step " + missionEvent.step + " blocked. " + detail);
        disseminateMissionEvent("blocked");
        renderMessages(panel);
        return;
      }
      missionEvent.draft = detail;
      appendAssistantMessage(
        "[DRAFT] " + detail + "\n" +
        (missionEvent.step < missionEvent.maxCycles ? missionEvent.marker : "Ring verified.")
      );
      if (missionEvent.step < missionEvent.maxCycles) {
        missionEvent.step += 1;
        missionEvent.retries = 0;
        missionEvent.fetchRetries = 0;
        missionEvent.state = "waiting response";
        renderMessages(panel);
        sendMissionStep(panel);
      } else {
        missionEvent.state = "closed";
        disseminateMissionEvent("closed, all rings verified");
        renderMessages(panel);
      }
    }).catch(function (error) {
      if (!missionEvent) return;
      missionEvent.fetchRetries = (missionEvent.fetchRetries || 0) + 1;
      if (missionEvent.fetchRetries <= 2) {
        appendAssistantMessage(
          "Step " + missionEvent.step + " connection lost (" + error.message +
          "). Recovering: resuming the same step, verified rings are not repeated."
        );
        persistMissionEvent();
        setTimeout(function () {
          if (missionEvent && missionEvent.surface) sendMissionStep(panel);
        }, 60000);
        return;
      }
      missionEvent.state = "blocked";
      appendAssistantMessage("[BLOCK] Step " + missionEvent.step + " blocked. Error: " + error.message);
      disseminateMissionEvent("blocked");
      renderMessages(panel);
    });
  }

  function sendMissionStep(panel) {
    if (!missionEvent) {
      return;
    }

    if (missionEvent.surface) {
      runMissionSurfaceStep(panel);
      return;
    }

    var text =
      "Mission Mode event. Objective: " + missionEvent.objective +
      ". " + planningText(missionEvent.known, missionEvent.toDiscover) +
      ". Step " + missionEvent.step + "/" + missionEvent.maxCycles +
      (missionEvent.draft ? ". Draft: " + missionEvent.draft : "") +
      ". Answer with [DRAFT] for the next step and end with " + missionEvent.marker +
      " to continue, or [BLOCK] when blocked.";

    window.__askAiLastSent = { v: text, t: Date.now() };
    var input = panel.querySelector('textarea[name="message"]');
    if (input && input.value.trim() === text) {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value").set.call(input, "");
      input.dispatchEvent(new Event("input", { bubbles: true }));
    }

    var telegramPanel = document.querySelector("[data-ask-ai-panel]");
    var telegramMode = !!(telegramPanel && telegramPanel.classList.contains("telegram-mode"));

    if (window.ipc) {
      window.ipc.postMessage((telegramMode ? "telegram_send\n" : "monitor_send\n") + text);
    }
    persistMissionEvent();
    armMissionWatchdog();
  }

  function renderLoading() {
    var last = messages.length ? messages[messages.length - 1].content : "";
    var mode = modeOf(last);
    var label = mode ? "Starting " + (MODE_LABELS[String(last || "").trim().toLowerCase()] ? last.trim() : mode + " mode") : "Searching courses";
    return (
      '<div class="max-w-[95%] text-sm leading-relaxed">' +
      '<div class="pt-2 h-12 animate-pulse text-sm text-gray-900" data-ai-loading="true">' +
      '<span class="inline-block w-4 text-center " data-ai-loading-spinner="true">' + loadingFrames[loadingFrameIndex] + "</span> " + label +
      "</div></div>"
    );
  }

  function scrollLogToBottom(panel) {
    var log = panel.querySelector('[role="log"] > div');
    if (log) {
      log.scrollTop = Math.max(0, log.scrollHeight - log.clientHeight);
    }
  }

  function getAssistantMessageNode(panel, index) {
    return panel.querySelector('[data-ai-message-index="' + index + '"]');
  }

  function findNextStreamingSpecial(text, fromIndex) {
    var candidates = [
      text.indexOf("![", fromIndex),
      text.indexOf("[", fromIndex),
      text.indexOf("**", fromIndex),
      text.indexOf("`", fromIndex),
      text.indexOf("/academy/", fromIndex),
    ].filter(function (index) {
      return index >= 0;
    });

    return candidates.length ? Math.min.apply(Math, candidates) : text.length;
  }

  function registerStreamingText(state, parent, value, rawStart, container) {
    var node = document.createTextNode("");

    parent.appendChild(node);
    state.textParts.push({
      node: node,
      container: container || null,
      value: value,
      rawStart: rawStart,
      rawEnd: rawStart + value.length,
    });

    return node;
  }

  function appendStreamingInline(state, parent, text, absoluteStart) {
    var index = 0;

    while (index < text.length) {
      var rest = text.slice(index);
      var image = rest.match(/^!\[([^\]]*)\]\((https?:\/\/[^)\s]+|\/[^)\s]+)\)/);
      var link = rest.match(/^\[([^\]]+)\]\((https?:\/\/[^)\s]+|\/[^)\s]+)\)/);
      var bold = rest.match(/^\*\*([^*]+)\*\*/);
      var code = rest.match(/^`([^`]+)`/);
      var academy = rest.match(/^\/academy\/[a-z0-9][a-z0-9\/_-]*/i);
      var element;
      var labelStart;

      if (image) {
        element = document.createElement("img");
        element.className = "ask-ai-course-image";
        element.src = image[2];
        element.alt = image[1];
        element.loading = "lazy";
        element.hidden = true;
        parent.appendChild(element);
        state.revealParts.push({
          node: element,
          rawStart: absoluteStart + index,
          rawEnd: absoluteStart + index + image[0].length,
          revealOnComplete: true,
        });
        index += image[0].length;
        continue;
      }

      if (link) {
        element = document.createElement("a");
        element.className = "link_link__hbWKh no-underline link_blend__JjXMT ask-ai-course-link";
        element.href = link[2];
        element.hidden = true;
        parent.appendChild(element);
        labelStart = absoluteStart + index + 1;
        registerStreamingText(state, element, link[1], labelStart, element);
        index += link[0].length;
        continue;
      }

      if (bold) {
        element = document.createElement("strong");
        element.hidden = true;
        parent.appendChild(element);
        labelStart = absoluteStart + index + 2;
        registerStreamingText(state, element, bold[1], labelStart, element);
        index += bold[0].length;
        continue;
      }

      if (code) {
        element = document.createElement("code");
        element.style.cssText = "font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:0.85em;background:var(--ds-gray-alpha-200);border-radius:4px;padding:0.1em 0.35em";
        element.hidden = true;
        parent.appendChild(element);
        registerStreamingText(state, element, code[1], absoluteStart + index + 1, element);
        index += code[0].length;
        continue;
      }

      if (academy) {
        element = document.createElement("a");
        element.className = "link_link__hbWKh no-underline link_blend__JjXMT ask-ai-course-link";
        element.href = academy[0];
        element.hidden = true;
        parent.appendChild(element);
        registerStreamingText(state, element, academy[0], absoluteStart + index, element);
        index += academy[0].length;
        continue;
      }

      var next = findNextStreamingSpecial(text, index + 1);
      var plain = text.slice(index, next);

      if (!plain) {
        plain = text.charAt(index);
        next = index + 1;
      }

      registerStreamingText(state, parent, plain, absoluteStart + index, null);
      index = next;
    }
  }

  function buildStreamingMarkdown(streamNode, fullText) {
    var state = {
      fullText: fullText,
      blocks: [],
      textParts: [],
      revealParts: [],
    };
    var cursor = 0;
    var currentList = null;

    streamNode.replaceChildren();

    while (cursor <= fullText.length) {
      var newline = fullText.indexOf("\n", cursor);
      var rawEnd = newline >= 0 ? newline : fullText.length;
      var rawLine = fullText.slice(cursor, rawEnd).replace(/\r$/, "");
      var trimmed = rawLine.trim();
      var leading = rawLine.length - rawLine.trimStart().length;
      var content = rawLine.slice(leading);
      var contentStart = cursor + leading;
      var block;
      var prefix;

      if (trimmed && /^```/.test(trimmed)) {
        currentList = null;
        var fenceEnd = fullText.indexOf("\n```", cursor);
        var codeStart = newline >= 0 ? newline + 1 : fullText.length;
        var codeEnd = fenceEnd >= 0 ? fenceEnd : fullText.length;
        block = document.createElement("pre");
        block.style.cssText = "font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px;line-height:1.55;background:var(--ds-gray-alpha-100);border:1px solid var(--ds-gray-alpha-200);border-radius:8px;padding:10px 12px;overflow-x:auto;white-space:pre;margin:0";
        block.hidden = true;
        streamNode.appendChild(block);
        state.blocks.push({ node: block, rawStart: codeStart });
        registerStreamingText(state, block, fullText.slice(codeStart, codeEnd), codeStart, null);
        if (fenceEnd < 0) break;
        var afterFence = fullText.indexOf("\n", fenceEnd + 1);
        if (afterFence < 0) break;
        cursor = afterFence + 1;
        continue;
      }

      if (trimmed) {
        if (/[\u251c\u2514\u2502]/.test(rawLine)) {
          currentList = null;
          block = document.createElement("pre");
          block.style.cssText = "font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px;line-height:1.55;background:var(--ds-gray-alpha-100);border:1px solid var(--ds-gray-alpha-200);border-radius:8px;padding:10px 12px;overflow-x:auto;white-space:pre;margin:0";
          block.hidden = true;
          streamNode.appendChild(block);
          state.blocks.push({ node: block, rawStart: cursor });
          registerStreamingText(state, block, rawLine, cursor, null);
        } else if (/^#{1,6}\s+/.test(content)) {
          currentList = null;
          prefix = content.match(/^#{1,6}\s+/)[0];
          content = content.slice(prefix.length);
          contentStart += prefix.length;
          block = document.createElement("h3");
          block.className = "font-semibold text-lg";
          block.hidden = true;
          streamNode.appendChild(block);
          state.blocks.push({ node: block, rawStart: contentStart });
          appendStreamingInline(state, block, content, contentStart);
        } else if (/^[-*]\s+/.test(content) || /^\d+\.\s+/.test(content)) {
          prefix = (content.match(/^[-*]\s+/) || content.match(/^\d+\.\s+/))[0];
          content = content.slice(prefix.length);
          contentStart += prefix.length;

          if (!currentList) {
            currentList = document.createElement("ul");
            currentList.className = "list-disc list-inside pl-2";
            currentList.hidden = true;
            streamNode.appendChild(currentList);
            state.blocks.push({ node: currentList, rawStart: contentStart });
          }

          block = document.createElement("li");
          block.className = "my-1";
          block.hidden = true;
          currentList.appendChild(block);
          state.blocks.push({ node: block, rawStart: contentStart });
          appendStreamingInline(state, block, content, contentStart);
        } else {
          currentList = null;
          block = document.createElement("p");
          block.className = "leading-6";
          block.hidden = true;
          streamNode.appendChild(block);
          state.blocks.push({ node: block, rawStart: contentStart });
          appendStreamingInline(state, block, content, contentStart);
        }
      } else {
        currentList = null;
      }

      if (newline < 0) {
        break;
      }

      cursor = newline + 1;
    }

    streamNode._askAiStreamState = state;
    return state;
  }

  function updateStreamingMarkdown(streamNode, fullText, rawCursor) {
    var state = streamNode._askAiStreamState;

    if (!state || state.fullText !== fullText) {
      state = buildStreamingMarkdown(streamNode, fullText);
    }

    state.blocks.forEach(function (part) {
      part.node.hidden = rawCursor <= part.rawStart;
    });

    state.textParts.forEach(function (part) {
      var visibleLength = Math.max(0, Math.min(part.value.length, rawCursor - part.rawStart));

      part.node.textContent = part.value.slice(0, visibleLength);
      if (part.container) {
        part.container.hidden = visibleLength === 0;
      }
    });

    state.revealParts.forEach(function (part) {
      part.node.hidden = part.revealOnComplete ? rawCursor < part.rawEnd : rawCursor <= part.rawStart;
    });
  }

  function updatePendingAssistantText(panel, index, fullText, rawCursor) {
    var messageNode = getAssistantMessageNode(panel, index);
    var streamNode = messageNode && messageNode.querySelector('[data-ai-stream-text="true"]');

    if (!streamNode) {
      return false;
    }

    updateStreamingMarkdown(streamNode, fullText, rawCursor);
    scrollLogToBottom(panel);
    return true;
  }

  function finalizeAssistantMessage(panel, index, message) {
    var messageNode = getAssistantMessageNode(panel, index);
    var contentNode = messageNode && messageNode.querySelector('[data-ai-assistant-content="true"]');

    if (!messageNode || !contentNode) {
      renderMessages(panel);
      return;
    }

    messageNode.removeAttribute("data-ai-pending");
    contentNode.innerHTML = renderMarkdown(message.content);
    messageNode.querySelectorAll('[data-ai-final-extras="true"]').forEach(function (node) {
      node.remove();
    });

    messageNode.insertAdjacentHTML(
      "beforeend",
      '<div data-ai-final-extras="true" style="display:contents">' +
        renderReferencedCourses(message.content) +
        renderResponseActions(index) +
      "</div>"
    );

    updateMode(panel);
    scrollLogToBottom(panel);
  }

  function chatTitle(chat) {
    var first = (chat.messages || []).find(function (m) { return m.role === "user"; });
    return first ? normalize(first.content).slice(0, 42) : "New Chat";
  }

  function persistChats() {
    try {
      localStorage.setItem("ask-ai-chats", JSON.stringify(chats.slice(0, 30)));
      localStorage.setItem("ask-ai-active-chat", activeChatId || "");
    } catch (e) {}
  }

  function persistActiveChat() {
    var chat = chats.find(function (c) { return c.id === activeChatId; });
    if (!chat) return;
    var nextMessages = messages.filter(function (m) { return !m.pending; }).map(function (m) {
      return { role: m.role, content: m.content };
    });
    if (JSON.stringify(chat.messages || []) !== JSON.stringify(nextMessages) || chat.mode !== activeMode) {
      chat.updated = Date.now();
    }
    chat.messages = nextMessages;
    chat.mode = activeMode;
    persistChats();
  }

  function loadChats() {
    try {
      chats = JSON.parse(localStorage.getItem("ask-ai-chats") || "[]");
      if (!Array.isArray(chats)) chats = [];
      activeChatId = localStorage.getItem("ask-ai-active-chat") || null;
    } catch (e) {
      chats = [];
      activeChatId = null;
    }
    var active = chats.find(function (c) { return c.id === activeChatId; }) || chats[0];
    if (!active) {
      active = { id: "chat-" + Date.now(), messages: [], mode: null, updated: Date.now() };
      chats = [active];
    }
    activeChatId = active.id;
    messages = (active.messages || []).slice();
    activeMode = active.mode || null;
    persistChats();
  }

  function chatGroupLabel(chat) {
    var day = 24 * 60 * 60 * 1000;
    var startOfToday = new Date();
    startOfToday.setHours(0, 0, 0, 0);
    var updated = chat.updated || 0;
    if (updated >= startOfToday.getTime()) return "Today";
    if (updated >= startOfToday.getTime() - day) return "Yesterday";
    if (updated >= startOfToday.getTime() - 7 * day) return "Previous 7 days";
    return "Older";
  }

  function closeChatMenu(panel) {
    var menu = panel.querySelector("[data-ask-ai-chat-menu]");
    var selector = panel.querySelector("[data-ask-ai-chat-selector]");
    if (menu) menu.classList.add("hidden");
    if (selector) selector.setAttribute("aria-expanded", "false");
  }

  function renderChatBar(panel) {
    var selector = panel.querySelector("[data-ask-ai-chat-selector]");
    var titleNode = panel.querySelector("[data-ask-ai-chat-title]");
    var list = panel.querySelector("[data-ask-ai-chat-list]");
    var newButton = panel.querySelector("[data-new-chat]");
    if (!selector || !titleNode || !list) return;
    var active = chats.find(function (chat) { return chat.id === activeChatId; });
    var hasMessages = !!(active && (active.messages || []).length) || messages.length > 0;
    var title = hasMessages && active ? chatTitle(active) : "New Chat";
    titleNode.textContent = title;
    selector.setAttribute("title", title);
    if (newButton) {
      newButton.classList.toggle("hidden", !hasMessages);
      newButton.classList.toggle("flex", hasMessages);
    }
    setActionButtonEnabled(getShareButton(panel), hasMessages);
    var past = chats.filter(function (chat) { return (chat.messages || []).length > 0; });
    if (!past.length) {
      list.innerHTML = '<div role="presentation" class="flex flex-col items-center text-center" style="gap:12px;padding:24px 12px;font-size:14px;line-height:20px;color:var(--ds-gray-900)"><span>No past chats yet.</span></div>';
      return;
    }
    var groups = [];
    past.forEach(function (chat) {
      var label = chatGroupLabel(chat);
      var group = groups.find(function (item) { return item.label === label; });
      if (!group) {
        group = { label: label, chats: [] };
        groups.push(group);
      }
      group.chats.push(chat);
    });
    list.innerHTML = groups.map(function (group) {
      return '<div role="presentation" style="padding:8px 12px 4px;font-size:12px;line-height:16px;font-weight:500;color:var(--ds-gray-900)">' + escapeHtml(group.label) + "</div>" +
        group.chats.map(function (chat) {
          var selected = chat.id === activeChatId;
          return '<button type="button" role="option" aria-selected="' + (selected ? "true" : "false") + '" data-chat-id="' + escapeHtml(chat.id) + '" title="' + escapeHtml(chatTitle(chat)) + '" class="w-full text-left truncate cursor-pointer hover:!bg-gray-alpha-100" style="padding:8px 12px;font-size:14px;line-height:20px;border-radius:6px;color:inherit;background:' + (selected ? "var(--ds-gray-alpha-200)" : "transparent") + '">' + escapeHtml(chatTitle(chat)) + "</button>";
        }).join("");
    }).join("");
  }

  function ensureChatBar(panel) {
    renderChatBar(panel);
  }

  function switchChat(panel, id) {
    if (id === activeChatId || isLoading) return;
    persistActiveChat();
    var chat = chats.find(function (c) { return c.id === id; });
    if (!chat) return;
    activeChatId = chat.id;
    messages = (chat.messages || []).slice();
    activeMode = chat.mode || null;
    missionSavedTab = false;
    persistChats();
    renderChatBar(panel);
    renderMessages(panel);
  }

  function newChat(panel) {
    if (isLoading) return;
    persistActiveChat();
    var chat = { id: "chat-" + Date.now(), messages: [], mode: null, updated: Date.now() };
    chats.unshift(chat);
    activeChatId = chat.id;
    messages = [];
    activeMode = null;
    missionSavedTab = false;
    persistChats();
    renderChatBar(panel);
    renderMessages(panel);
    var input = getInput(panel);
    if (input) input.focus();
  }

  function renderMessages(panel) {
    var logContent = getLogContent(panel);

    if (!logContent) {
      return;
    }

    logContent.innerHTML = messages
      .map(function (message, index) {
        return message.role === "user" ? renderUserMessage(message.content) : renderAssistantMessageFromState(message, index);
      })
      .join("") + (isWaitingForResponse ? renderLoading() : "") + renderSavedMissionEvents() + renderMissionSetup() + renderMissionStatus();

    persistActiveChat();
    ensureChatBar(panel);
    renderChatBar(panel);
    updateMode(panel);
    scrollLogToBottom(panel);
  }

  function getMarkdownTranscript() {
    return messages
      .map(function (message) {
        return (message.role === "user" ? "Usuário" : "IA") + ":\n" + message.content;
      })
      .join("\n\n");
  }

  function copyText(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text);
    }

    var input = document.createElement("textarea");
    input.value = text;
    input.style.position = "fixed";
    input.style.opacity = "0";
    document.body.appendChild(input);
    input.select();
    document.execCommand("copy");
    input.remove();
    return Promise.resolve();
  }

  function setCopyLayerState(layer, isVisible) {
    if (!layer) {
      return;
    }

    layer.classList.toggle("opacity-100", isVisible);
    layer.classList.toggle("scale-100", isVisible);
    layer.classList.toggle("opacity-0", !isVisible);
    layer.classList.toggle("scale-50", !isVisible);
  }

  function setCopyButtonCopied(button, isCopied) {
    var status;
    var iconWrap;
    var layers;

    if (!button) {
      return;
    }

    status = button.querySelector("[data-ai-copy-status]");
    iconWrap = button.querySelector(".relative.size-4");
    layers = iconWrap ? Array.from(iconWrap.children) : [];

    if (isCopied && !status) {
      var span = button.querySelector("span");

      if (span) {
        span.insertAdjacentHTML("afterbegin", '<div aria-live="assertive" class="sr-only" role="status" data-ai-copy-status="true">Copied!</div>');
      }
    }

    if (!isCopied && status) {
      status.remove();
    }

    setCopyLayerState(layers[0], isCopied);
    setCopyLayerState(layers[1], !isCopied);
  }

  function showCopyConfirmation(button) {
    if (!button) {
      return;
    }

    window.clearTimeout(button._askAiCopyTimer);
    setCopyButtonCopied(button, true);
    button._askAiCopyTimer = window.setTimeout(function () {
      setCopyButtonCopied(button, false);
      button._askAiCopyTimer = null;
    }, 1500);
  }

  function copyAndConfirm(button, text) {
    if (!text) {
      return;
    }

    copyText(text)
      .then(function () {
        showCopyConfirmation(button);
      })
      .catch(function () {
        showCopyConfirmation(button);
      });
  }

  function setActionHover(button, isHovering) {
    var feedbackType;

    if (!button) {
      return;
    }

    feedbackType = button.getAttribute("data-ai-feedback");

    if (button.getAttribute("data-feedback-disabled") === "true") {
      if (button.getAttribute("data-selected") === "true") {
        button.style.color = isHovering ? (feedbackType === "up" ? "rgb(29, 78, 216)" : "rgb(185, 28, 28)") : "";
      }

      button.style.background = "var(--ds-gray-alpha-200)";
      return;
    }

    button.style.background = isHovering ? "var(--ds-gray-alpha-200)" : "";
  }

  function resetChat(panel) {
    activeRequestId += 1;
    messages = [];
    activeMode = null;
    missionEvent = null;
    clearMissionWatchdog();
    persistMissionEvent();
    isLoading = false;
    isWaitingForResponse = false;

    if (abortController) {
      abortController.abort();
      abortController = null;
    }

    stopLoadingAnimation();
    stopTypingAnimation();

    var input = getInput(panel);
    var logContent = getLogContent(panel);

    if (input) {
      input.value = "";
    }

    if (logContent) {
      logContent.innerHTML = "";
    }

    persistActiveChat();
    renderChatBar(panel);
    updateMode(panel);
  }

  function setErrorMessage(panel, message) {
    messages.push({ role: "assistant", content: message });
    isLoading = false;
    isWaitingForResponse = false;
    abortController = null;
    stopLoadingAnimation();
    stopTypingAnimation();
    renderMessages(panel);
  }

  function startLoadingAnimation(panel) {
    stopLoadingAnimation();
    loadingFrameIndex = 0;
    loadingTimer = window.setInterval(function () {
      var spinner;

      loadingFrameIndex = (loadingFrameIndex + 1) % loadingFrames.length;
      spinner = panel.querySelector("[data-ai-loading-spinner]");

      if (spinner) {
        spinner.textContent = loadingFrames[loadingFrameIndex];
      }
    }, 120);
  }

  function stopLoadingAnimation() {
    if (loadingTimer) {
      window.clearInterval(loadingTimer);
      loadingTimer = null;
    }
  }

  function stopTypingAnimation() {
    if (typingTimer !== null) {
      window.cancelAnimationFrame(typingTimer);
      typingTimer = null;
    }
    typingLastFrameAt = 0;
  }

  function typeAssistantReply(panel, message, fullText) {
    var cursor = 0;
    var chunkSize = Math.max(2, Math.ceil(fullText.length / 240));
    var messageIndex = messages.indexOf(message);

    stopTypingAnimation();
    renderMessages(panel);
    typingLastFrameAt = 0;

    function tick(timestamp) {
      if (!message.pending) {
        typingTimer = null;
        typingLastFrameAt = 0;
        return;
      }

      if (!typingLastFrameAt || timestamp - typingLastFrameAt >= typingFrameIntervalMs) {
        typingLastFrameAt = timestamp;
        cursor = Math.min(fullText.length, cursor + chunkSize);
        message.content = fullText.slice(0, cursor);

        if (!updatePendingAssistantText(panel, messageIndex, fullText, cursor)) {
          renderMessages(panel);
          updatePendingAssistantText(panel, messageIndex, fullText, cursor);
        }

        if (cursor >= fullText.length) {
          message.pending = false;
          isLoading = false;
          typingTimer = null;
          typingLastFrameAt = 0;
          finalizeAssistantMessage(panel, messageIndex, message);
          return;
        }
      }

      typingTimer = window.requestAnimationFrame(tick);
    }

    typingTimer = window.requestAnimationFrame(tick);
  }

  function cancelCurrentWork(panel) {
    var lastMessage;

    activeRequestId += 1;

    if (abortController) {
      abortController.abort();
      abortController = null;
    }

    stopLoadingAnimation();
    stopTypingAnimation();
    isLoading = false;
    isWaitingForResponse = false;

    lastMessage = messages[messages.length - 1];

    if (lastMessage && lastMessage.role === "assistant" && lastMessage.pending) {
      if (lastMessage.content) {
        var pendingNode = getAssistantMessageNode(panel, messages.length - 1);
        var streamNode = pendingNode && pendingNode.querySelector('[data-ai-stream-text="true"]');
        var visibleText = streamNode ? streamNode.innerText.trim() : "";

        lastMessage.content = visibleText || lastMessage.content.replace(/[!\[\]()*]+/g, " ").replace(/\s+/g, " ").trim();
        lastMessage.pending = false;
      } else {
        messages.pop();
      }
    }

    renderMessages(panel);
  }

  function requestAssistantReply(panel) {
    var requestId = ++activeRequestId;

    abortController = new AbortController();

    return fetch(apiUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        messages: messages,
        courses: getCourses(),
        mode: modeOf(messages.length ? messages[messages.length - 1].content : ""),
        context: surfaceContext(),
      }),
      signal: abortController.signal,
    })
      .then(function (response) {
        return response.json().then(function (body) {
          if (!response.ok) {
            throw new Error(body && body.error ? body.error : "Groq API request failed.");
          }

          return body;
        });
      })
      .then(function (body) {
        if (requestId !== activeRequestId) {
          return;
        }

        var content = cleanAssistantContent(body.content) || "I could not generate a response.";
        stopLoadingAnimation();
        isWaitingForResponse = false;
        abortController = null;
        var assistantMessage = { role: "assistant", content: "", pending: true };
        messages.push(assistantMessage);
        typeAssistantReply(panel, assistantMessage, content);
      })
      .catch(function (error) {
        if (requestId !== activeRequestId) {
          return;
        }

        if (error.name === "AbortError") {
          isLoading = false;
          isWaitingForResponse = false;
          abortController = null;
          stopLoadingAnimation();
          stopTypingAnimation();
          renderMessages(panel);
          return;
        }

        setErrorMessage(panel, error.message || "I could not connect to the AI service.");
      });
  }

  function sendMessage(panel, text) {
    var input = getInput(panel);
    var content = String(text || "").trim();

    if (!content || isLoading) {
      return;
    }

    if (input) {
      input.value = "";
    }

    messages.push({ role: "user", content: content });
    isLoading = true;
    isWaitingForResponse = true;
    startLoadingAnimation(panel);
    renderMessages(panel);
    requestAssistantReply(panel);
  }

  function appendLocalMessage(text) {
    var panel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
    var content = String(text || "");

    if (!panel || !/\S/.test(content)) {
      return false;
    }

    var input = getInput(panel);

    if (input) {
      input.value = "";
    }

    messages.push({ role: "user", content: content });
    renderMessages(panel);
    updateSubmitButton(panel);
    return true;
  }

  window.__askAiAppendLocal = appendLocalMessage;

  function appendAssistantMessage(text) {
    var panel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
    var content = String(text || "");

    if (!panel || !/\S/.test(content)) {
      return false;
    }

    if (isLoading) {
      cancelCurrentWork(panel);
    }

    messages.push({ role: "assistant", content: content });
    advanceMissionEvent(content);
    renderMessages(panel);
    updateSubmitButton(panel);
    return true;
  }

  window.__askAiAppendAssistant = appendAssistantMessage;
  window.__askAiSpy = function () { return renderSpyReport(); };
  syncHookDefinitions();
  setTimeout(restoreMissionEvent, 1500);

  function openPanel(panel) {
    if (!panel) {
      return false;
    }

    applyPanelLayout(panel);
    ensureChatBar(panel);
    renderChatBar(panel);
    panel.classList.remove(closedWidthClass, "overflow-hidden");
    panel.classList.add(openWidthClass);
    panel.setAttribute("aria-hidden", "false");
    document.documentElement.setAttribute("data-ask-ai-open", "");
    setButtonsExpanded(true);
    setHeaderLogoCompact(true);

    window.requestAnimationFrame(function () {
      var input = getInput(panel);
      if (input) {
        input.focus();
      }
    });
    return true;
  }

  function closePanel(panel) {
    if (!panel) {
      return false;
    }

    panel.classList.remove(openWidthClass);
    panel.classList.add(closedWidthClass, "overflow-hidden");
    panel.setAttribute("aria-hidden", "true");
    document.documentElement.removeAttribute("data-ask-ai-open");
    setButtonsExpanded(false);
    setHeaderLogoCompact(false);
    return true;
  }

  function togglePanel(source) {
    overlayManager.toggle("ask-ai", { source: source || "launcher" });
  }

  overlayManager.register("ask-ai", {
    group: "panel",
    blocksScroll: false,
    dismissOnEscape: false,
    closeGroupsOnOpen: ["modal", "context-menu"],
    open: function () {
      return openPanel(getChatPanel());
    },
    close: function () {
      return closePanel(getChatPanel());
    },
  });

  function init() {
    var panel = getChatPanel();
    var form;
    var input;

    if (!panel) {
      return;
    }

    panel.classList.remove(openWidthClass);
    panel.classList.add(closedWidthClass, "overflow-hidden");
    panel.setAttribute("aria-hidden", "true");
    document.documentElement.removeAttribute("data-ask-ai-open");
    setButtonsExpanded(false);
    setHeaderLogoCompact(false);

    applyPanelLayout(panel);
    loadChats();
    ensureChatBar(panel);
    renderChatBar(panel);
    if (messages.length) {
      renderMessages(panel);
    } else {
      updateMode(panel);
    }

    form = getForm(panel);
    input = getInput(panel);

    if (input) {
      input.addEventListener("input", function () {
        updateMode(panel);
      });
    }

    if (form) {
      form.addEventListener("submit", function (event) {
        event.preventDefault();

        if (isLoading) {
          cancelCurrentWork(panel);
          return;
        }

        sendMessage(panel, input && input.value);
      });
    }

    document.addEventListener(
      "pointerdown",
      function (event) {
        var stopButton =
          event.target && event.target.closest
            ? event.target.closest('button[data-ai-stop="true"]')
            : null;

        if (!stopButton || !panel.contains(stopButton)) {
          return;
        }

        event.preventDefault();
        event.stopPropagation();
        cancelCurrentWork(panel);
      },
      true
    );

    document.addEventListener("click", function (event) {
      var target = event.target;
      var askButton;
      var closeButton;
      var copyButton;
      var feedbackButton;
      var stopButton;
      var suggestionButton;

      if (!target || !target.closest) {
        return;
      }

      askButton = target.closest('button[aria-label="Ask AI"]');
      closeButton = target.closest('button[aria-label="Close chat"]');
      copyButton = target.closest('button[aria-label="Copy chat as markdown"]');
      feedbackButton = target.closest("[data-ai-feedback]");
      stopButton = target.closest('button[data-ai-stop="true"]');
      suggestionButton = target.closest('[data-radix-scroll-area-viewport] button');

      var chatSelector = target.closest("[data-ask-ai-chat-selector]");
      if (chatSelector && panel.contains(chatSelector)) {
        event.preventDefault();
        var menu = panel.querySelector("[data-ask-ai-chat-menu]");
        var willOpen = menu && menu.classList.contains("hidden");
        renderChatBar(panel);
        if (menu) menu.classList.toggle("hidden", !willOpen);
        chatSelector.setAttribute("aria-expanded", willOpen ? "true" : "false");
        return;
      }

      var chatChip = target.closest("[data-chat-id]");
      if (chatChip && panel.contains(chatChip)) {
        event.preventDefault();
        closeChatMenu(panel);
        switchChat(panel, chatChip.getAttribute("data-chat-id"));
        return;
      }

      if (target.closest("[data-new-chat]") && panel.contains(target)) {
        event.preventDefault();
        closeChatMenu(panel);
        newChat(panel);
        return;
      }

      if (target.closest("[data-share-chat]") && panel.contains(target)) {
        event.preventDefault();
        copyText(getMarkdownTranscript());
        return;
      }

      if (!target.closest("[data-ask-ai-chats]")) {
        closeChatMenu(panel);
      }

      if (target.closest("[data-mission-arm]") && panel.contains(target)) {
        event.preventDefault();
        armMissionEvent(panel);
        return;
      }

      if (target.closest("[data-mission-events]") && panel.contains(target)) {
        event.preventDefault();
        activeMode = "mission";
        missionEvent = null;
        clearMissionWatchdog();
        persistMissionEvent();
        missionSavedTab = !missionSavedTab;
        renderMessages(panel);
        return;
      }

      var missionRun = target.closest("[data-mission-run]");
      if (missionRun && panel.contains(missionRun)) {
        event.preventDefault();
        var runItem = savedMissionEvents()[parseInt(missionRun.getAttribute("data-mission-run"), 10)];
        if (runItem && runItem.surface) {
          activeMode = "mission";
          missionSavedTab = false;
          missionEvent = { objective: runItem.objective, known: runItem.known || "", toDiscover: runItem.toDiscover || "", marker: runItem.marker || "[CONTINUE]", maxCycles: runItem.surface.length, step: 1, state: "waiting response", draft: null, retries: 0, surface: runItem.surface };
          renderMessages(panel);
          sendMissionStep(panel);
        } else if (runItem) {
          missionEvent = { objective: runItem.objective, known: runItem.known || "", toDiscover: runItem.toDiscover || "", marker: runItem.marker, maxCycles: runItem.maxCycles, step: 1, state: "waiting response", draft: null, retries: 0 };
          renderMessages(panel);
          sendMissionStep(panel);
        }
        return;
      }

      var missionEdit = target.closest("[data-mission-edit]");
      if (missionEdit && panel.contains(missionEdit)) {
        event.preventDefault();
        var editItem = savedMissionEvents()[parseInt(missionEdit.getAttribute("data-mission-edit"), 10)];
        if (editItem) {
          var objectiveInput = panel.querySelector("[data-mission-objective]");
          var knownInput = panel.querySelector("[data-mission-known]");
          var toDiscoverInput = panel.querySelector("[data-mission-to-discover]");
          var markerInput = panel.querySelector("[data-mission-marker]");
          var cyclesInput = panel.querySelector("[data-mission-max-cycles]");
          if (objectiveInput) objectiveInput.value = editItem.objective;
          if (knownInput) knownInput.value = editItem.known || "";
          if (toDiscoverInput) toDiscoverInput.value = editItem.toDiscover || "";
          if (markerInput) markerInput.value = editItem.marker;
          if (cyclesInput) cyclesInput.value = editItem.maxCycles;
        }
        return;
      }

      var missionDelete = target.closest("[data-mission-delete]");
      if (missionDelete && panel.contains(missionDelete)) {
        event.preventDefault();
        var savedAfterDelete = savedMissionEvents();
        var removedEvent = savedAfterDelete.splice(parseInt(missionDelete.getAttribute("data-mission-delete"), 10), 1)[0];
        try { localStorage.setItem("mission-events", JSON.stringify(savedAfterDelete)); } catch (e) {}
        if (removedEvent) skeletonAction({ action: "delete_hook", objective: removedEvent.objective });
        renderMessages(panel);
        return;
      }

      if (target.closest("[data-mission-stop]") && panel.contains(target)) {
        event.preventDefault();
        missionEvent = null;
        clearMissionWatchdog();
        persistMissionEvent();
        renderMessages(panel);
        return;
      }

      if (stopButton && panel.contains(stopButton)) {
        event.preventDefault();
        event.stopPropagation();
        cancelCurrentWork(panel);
        return;
      }

      if (askButton) {
        event.preventDefault();

        togglePanel(askButton.hasAttribute("data-academy-ask-ai") ? "academy" : "launcher");
        return;
      }

      if (closeButton && panel.contains(closeButton)) {
        event.preventDefault();
        overlayManager.close("ask-ai", { source: "close-button" });
        return;
      }

      if (copyButton && panel.contains(copyButton)) {
        var messageIndex = copyButton.getAttribute("data-copy-message-index");

        event.preventDefault();

        if (messageIndex !== null) {
          var copiedMessage = messages[Number(messageIndex)];

          if (copiedMessage && copiedMessage.content) {
            copyAndConfirm(copyButton, copiedMessage.content);
          }

          return;
        }

        if (messages.length > 0) {
          copyAndConfirm(copyButton, getMarkdownTranscript());
        }

        return;
      }

      if (feedbackButton && panel.contains(feedbackButton)) {
        var actions = feedbackButton.closest("[data-ai-actions]");

        event.preventDefault();

        if (actions && actions.getAttribute("data-feedback-locked") === "true") {
          return;
        }

        if (actions) {
          actions.setAttribute("data-feedback-locked", "true");
          Array.from(actions.querySelectorAll("[data-ai-feedback]")).forEach(function (button) {
            button.style.background = "var(--ds-gray-alpha-200)";
            button.style.color = "";
            button.style.cursor = "default";
            button.style.userSelect = "none";
            button.classList.add("opacity-50", "shadow-none");
            button.setAttribute("data-feedback-disabled", "true");
            button.removeAttribute("data-selected");
          });
        }

        feedbackButton.setAttribute("data-selected", "true");
        feedbackButton.classList.add(feedbackButton.getAttribute("data-ai-feedback") === "up" ? "hover:text-blue-700!" : "hover:text-red-700!");
        return;
      }

      if (suggestionButton && panel.contains(suggestionButton)) {
        event.preventDefault();
        sendMessage(panel, suggestionButton.textContent);
      }
    });

    document.addEventListener("pointerover", function (event) {
      var button;

      if (!event.target || !event.target.closest) {
        return;
      }

      button = event.target.closest("[data-ai-actions] button");

      if (!button || !panel.contains(button) || button.contains(event.relatedTarget)) {
        return;
      }

      setActionHover(button, true);
    });

    document.addEventListener("pointerout", function (event) {
      var button;

      if (!event.target || !event.target.closest) {
        return;
      }

      button = event.target.closest("[data-ai-actions] button");

      if (!button || !panel.contains(button) || button.contains(event.relatedTarget)) {
        return;
      }

      setActionHover(button, false);
    });

    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape") {
        closeChatMenu(panel);
      }
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "i") {
        event.preventDefault();
        togglePanel("keyboard");
      }
    });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();

}catch(e){console.error('AskAi',e)}
});
;
document.addEventListener('DOMContentLoaded',function(){
