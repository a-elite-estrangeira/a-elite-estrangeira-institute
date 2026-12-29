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
    return (
      bottomArea &&
      (bottomArea.querySelector("[data-emergency-options]") ||
        bottomArea.firstElementChild)
    );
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

  function renderModelTabs(panel) {
    panel.querySelectorAll("[data-ask-ai-model]").forEach(function (tab) {
      var selected = tab.getAttribute("data-ask-ai-model") === activeModel;
      tab.setAttribute("aria-selected", selected ? "true" : "false");
      tab.style.background = selected ? "var(--ds-gray-alpha-200)" : "transparent";
    });
  }

  function selectModel(panel, model) {
    if (model !== "muse" && model !== "ask-ai") {
      return;
    }
    activeModel = model;
    renderModelTabs(panel);
    persistActiveChat();
    var input = getInput(panel);
    if (input) input.focus();
  }

