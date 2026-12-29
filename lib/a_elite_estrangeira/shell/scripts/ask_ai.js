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
