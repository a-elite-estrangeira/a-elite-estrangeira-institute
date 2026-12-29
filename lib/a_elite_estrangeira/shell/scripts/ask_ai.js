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
    if (JSON.stringify(chat.messages || []) !== JSON.stringify(nextMessages) || chat.mode !== activeMode || chat.model !== activeModel) {
      chat.updated = Date.now();
    }
    chat.messages = nextMessages;
    chat.mode = activeMode;
    chat.model = activeModel;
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
    activeModel = active.model === "ask-ai" ? "ask-ai" : "muse";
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
    renderModelTabs(panel);
  }

  function switchChat(panel, id) {
    if (id === activeChatId || isLoading) return;
    persistActiveChat();
    var chat = chats.find(function (c) { return c.id === id; });
    if (!chat) return;
    activeChatId = chat.id;
    messages = (chat.messages || []).slice();
    activeMode = chat.mode || null;
    activeModel = chat.model === "ask-ai" ? "ask-ai" : "muse";
    missionSavedTab = false;
    persistChats();
    renderChatBar(panel);
    renderMessages(panel);
  }

  function newChat(panel) {
    if (isLoading) return;
    persistActiveChat();
    var chat = { id: "chat-" + Date.now(), messages: [], mode: null, model: activeModel, updated: Date.now() };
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
        courses: activeModel === "ask-ai" ? getCourses() : [],
        model: activeModel,
        mode: modeOf(messages.length ? messages[messages.length - 1].content : ""),
        context: activeMode === "mission" ? surfaceContext() : { path: location.pathname || "/", museLoaded: missionSurfaceOpen() },
      }),
      signal: abortController.signal,
    })
      .then(function (response) {
        return response.json().then(function (body) {
          if (!response.ok) {
            throw new Error(body && body.error ? body.error : "Ask AI request failed.");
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


  var MICROTASK_CATALOG = [
    { action: "open_ask_ai", level: 1, allowed: "panel_only", budgetMs: 250 },
    { action: "sense_skeleton", level: 2, allowed: "read_only", budgetMs: 250 },
    { action: "collect_filesystem", level: 2, allowed: "read_only", budgetMs: 250 },
    { action: "collect_database", level: 2, allowed: "read_only", budgetMs: 250 },
    { action: "process_pressure", level: 2, allowed: "read_only", budgetMs: 100 },
    { action: "analyze_security", level: 2, allowed: "read_only", budgetMs: 100 },
    { action: "disseminate_tabs", level: 2, allowed: "read_only", budgetMs: 100 }
  ];

  function microtaskArm(action) {
    return MICROTASK_CATALOG.find(function (arm) { return arm.action === action; }) || null;
  }

  function microtaskSurface() {
    var panelPage = document.querySelector("main[data-panel-page], section[data-panel-page]");
    if (panelPage) return panelPage.getAttribute("data-panel-page");
    var account = document.querySelector("[data-account-mount]");
    if (account) return account.getAttribute("data-account-mount");
    return window.location.pathname;
  }

  var microtaskPendingPredict = null;

  function microtaskContextAction(surface) {
    var bySurface = {
      admin: "analyze_security",
      exterior: "sense_skeleton",
      client: "collect_database",
      login: "analyze_security",
      signup: "analyze_security",
      "/login": "analyze_security",
      "/signup": "analyze_security",
      "/illuminati-dwb-monitoring": "analyze_security",
      "/illuminati-mission-control": "disseminate_tabs",
      "/illuminati-career-control": "collect_database",
      "/illuminati-career-control/files": "collect_database",
      "/illuminati-bhv-telegram": "process_pressure",
      "/illuminati-whatsapp-leads": "process_pressure"
    };
    return bySurface[surface] || "open_ask_ai";
  }

  function microtaskFeedback() {
    try {
      var parsed = JSON.parse(localStorage.getItem("microtask-predict-feedback") || "[]");
      return Array.isArray(parsed) ? parsed : [];
    } catch (e) {
      return [];
    }
  }

  function recordMicrotaskFeedback(action, surface, outcome) {
    var feedback = microtaskFeedback();
    feedback.unshift({
      action: action, surface: surface, outcome: outcome,
      at: new Date().toISOString()
    });
    try {
      localStorage.setItem("microtask-predict-feedback", JSON.stringify(feedback.slice(0, 50)));
    } catch (e) {}
    return feedback[0];
  }

  function microtaskStats() {
    var byAction = {};
    MICROTASK_CATALOG.forEach(function (arm, index) {
      byAction[arm.action] = {
        action: arm.action, order: index, runs: 0, ok: 0, errors: 0,
        totalMs: 0, avgMs: null, maxMs: null, breaches: 0, errorRate: 0,
        budgetMs: arm.budgetMs, effectiveBudgetMs: arm.budgetMs,
        lastOk: null, lastError: null
      };
    });
    microtaskHistory().slice().reverse().forEach(function (run) {
      var stat = run && byAction[run.action];
      if (!stat) return;
      stat.runs += 1;
      if (run.ok === false) {
        stat.errors += 1;
        stat.lastOk = false;
        stat.lastError = run.detail || "error";
      } else {
        stat.ok += 1;
        stat.lastOk = true;
      }
      if (typeof run.ms === "number") {
        stat.totalMs += run.ms;
        stat.maxMs = stat.maxMs === null ? run.ms : Math.max(stat.maxMs, run.ms);
        if (run.ms > stat.budgetMs) stat.breaches += 1;
      }
    });
    Object.keys(byAction).forEach(function (action) {
      var stat = byAction[action];
      stat.avgMs = stat.runs ? Math.round(stat.totalMs / stat.runs) : null;
      stat.errorRate = stat.runs ? stat.errors / stat.runs : 0;
      if (stat.ok >= 3 && stat.errors === 0 && stat.avgMs !== null &&
          stat.avgMs * 4 < stat.budgetMs) {
        stat.effectiveBudgetMs = Math.max(50, Math.ceil(stat.avgMs * 2));
      }
    });
    return byAction;
  }

  function microtaskLessons() {
    var stats = microtaskStats();
    var lessons = [];
    MICROTASK_CATALOG.forEach(function (arm) {
      var stat = stats[arm.action];
      if (stat.errors >= 2 && stat.lastOk === false) {
        lessons.push({
          action: arm.action, rule: "demote_until_success",
          evidence: stat.errors + " errors in " + stat.runs +
            " runs, last run failed: " + stat.lastError,
          effect: "ranked last and never predicted warm until a run " +
            "succeeds; a command still runs it"
        });
      }
      if (stat.breaches >= 2) {
        lessons.push({
          action: arm.action, rule: "budget_breach_watch",
          evidence: stat.breaches + " runs over the declared " +
            stat.budgetMs + "ms budget, avg " + stat.avgMs +
            "ms, max " + stat.maxMs + "ms",
          effect: "ranked below arms inside budget; the budget is " +
            "not loosened to hide slowness"
        });
      }
      if (stat.effectiveBudgetMs < stat.budgetMs) {
        lessons.push({
          action: arm.action, rule: "budget_tightened",
          evidence: stat.ok + " clean runs averaging " + stat.avgMs +
            "ms against a " + stat.budgetMs + "ms budget",
          effect: "effective budget tightened to " +
            stat.effectiveBudgetMs + "ms until measurement says otherwise"
        });
      }
    });
    try {
      localStorage.setItem("microtask-lessons", JSON.stringify(lessons));
    } catch (e) {}
    return lessons;
  }

  function microtaskRank() {
    var stats = microtaskStats();
    var demoted = {};
    var watched = {};
    microtaskLessons().forEach(function (lesson) {
      if (lesson.rule === "demote_until_success") demoted[lesson.action] = true;
      if (lesson.rule === "budget_breach_watch") watched[lesson.action] = true;
    });
    return MICROTASK_CATALOG.map(function (arm) {
      var stat = stats[arm.action];
      return {
        action: arm.action, order: stat.order, runs: stat.runs, ok: stat.ok,
        errors: stat.errors, errorRate: stat.errorRate, avgMs: stat.avgMs,
        maxMs: stat.maxMs, breaches: stat.breaches,
        budgetMs: stat.budgetMs, effectiveBudgetMs: stat.effectiveBudgetMs,
        demoted: !!demoted[arm.action], watched: !!watched[arm.action]
      };
    }).sort(function (a, b) {
      if (a.demoted !== b.demoted) return a.demoted ? 1 : -1;
      if (a.watched !== b.watched) return a.watched ? 1 : -1;
      if (a.errorRate !== b.errorRate) return a.errorRate - b.errorRate;
      var aMs = a.avgMs === null ? Number.MAX_SAFE_INTEGER : a.avgMs;
      var bMs = b.avgMs === null ? Number.MAX_SAFE_INTEGER : b.avgMs;
      if (aMs !== bMs) return aMs - bMs;
      return a.order - b.order;
    }).map(function (entry, index) {
      entry.rank = index + 1;
      entry.moved = index !== entry.order;
      return entry;
    });
  }

  function microtaskPredict(surface) {
    var counts = {};
    var ignored = {};
    microtaskHistory().forEach(function (run) {
      if (run && run.ok !== false && run.surface === surface && microtaskArm(run.action)) {
        counts[run.action] = (counts[run.action] || 0) + 1;
      }
    });
    microtaskFeedback().forEach(function (item) {
      if (item && item.outcome === "ignored" && item.surface === surface && microtaskArm(item.action)) {
        ignored[item.action] = (ignored[item.action] || 0) + 1;
      }
    });
    var scores = Object.keys(counts).map(function (action) {
      return {
        action: action,
        runs: counts[action],
        ignored: ignored[action] || 0,
        score: Math.max(0, counts[action] - (ignored[action] || 0))
      };
    }).filter(function (item) { return item.score > 0; });
    var total = scores.reduce(function (sum, item) { return sum + item.score; }, 0);
    scores.sort(function (a, b) { return b.score - a.score; });
    var winner = scores[0] || null;
    var tied = !!(winner && scores[1] && scores[1].score === winner.score);
    if (!winner || tied || total < 3 || winner.score < 3 || winner.score / total < 0.6) {
      return null;
    }
    return {
      action: winner.action,
      surface: surface,
      runs: winner.runs,
      ignored: winner.ignored,
      score: winner.score,
      total: total,
      share: winner.score / total,
      basis: "predicted from measured history: " + winner.score + " of " + total +
        " scored runs on " + surface + " were " + winner.action +
        " (" + winner.runs + " runs, " + winner.ignored +
        " ignored); warm only, confirm with one tap, ignoring teaches, never runs alone"
    };
  }

  function microtaskOffered() {
    var surface = microtaskSurface();
    var predicted = microtaskPredict(surface);
    var lessons = microtaskLessons();
    var rank = microtaskRank();
    var blocking = predicted ? lessons.find(function (lesson) {
      return lesson.action === predicted.action &&
        lesson.rule === "demote_until_success";
    }) : null;
    var reordered = rank.some(function (entry) {
      return entry.moved && entry.runs > 0;
    });
    var selfImproved = lessons.length > 0 || reordered;
    var action = predicted && !blocking ?
      predicted.action : microtaskContextAction(surface);
    var basis = predicted && !blocking ? predicted.basis :
      "current surface sensed before offering; no arm runs without a command";
    if (blocking) {
      basis = "lesson rule demote_until_success blocks the warm predict " +
        "for " + blocking.action + " (" + blocking.evidence + "); " +
        blocking.effect + "; context arm offered instead";
    } else if (lessons.length) {
      basis += "; level 4 lessons active: " + lessons.map(function (lesson) {
        return lesson.action + " " + lesson.rule;
      }).join(", ");
    }
    return {
      action: action,
      surface: surface,
      path: window.location.pathname,
      allowed: microtaskArm(action).allowed,
      level: selfImproved ? 4 : (predicted && !blocking ? 3 : 2),
      predicted: !!(predicted && !blocking),
      warm: !!(predicted && !blocking),
      predict: blocking ? null : predicted,
      lessons: lessons,
      rank: rank,
      basis: basis
    };
  }

  function microtaskIgnore() {
    var offered = microtaskOffered();
    if (!offered.predicted) return null;
    microtaskPendingPredict = null;
    var record = recordMicrotaskFeedback(offered.action, offered.surface, "ignored");
    renderMicrotaskOffer();
    return record;
  }

  function renderMicrotaskOffer() {
    var surface = microtaskSurface();
    var panel = getChatPanel();
    var panelOpen = !!(panel && isPanelOpen(panel));
    if (microtaskPendingPredict && microtaskPendingPredict.surface !== surface && panelOpen) {
      recordMicrotaskFeedback(
        microtaskPendingPredict.action, microtaskPendingPredict.surface, "ignored"
      );
      microtaskPendingPredict = null;
    }
    var offered = microtaskOffered();
    if (offered.predicted && panelOpen) {
      microtaskPendingPredict = { action: offered.action, surface: offered.surface };
    } else if (!offered.predicted) {
      microtaskPendingPredict = null;
    }
    document.documentElement.setAttribute("data-microtask-offered", offered.action);
    document.documentElement.setAttribute("data-microtask-surface", offered.surface);
    document.documentElement.setAttribute("data-microtask-level", String(offered.level));
    document.documentElement.setAttribute(
      "data-microtask-predicted", offered.predicted ? "true" : "false"
    );
    document.documentElement.setAttribute(
      "data-microtask-rank",
      offered.rank.map(function (entry) { return entry.action; }).join(",")
    );
    document.documentElement.setAttribute(
      "data-microtask-lessons", String(offered.lessons.length)
    );
    var button = document.querySelector("[data-microtask-offer]");
    if (button) {
      button.textContent = offered.predicted ?
        offered.action + " " + offered.predict.score + "/" + offered.predict.total :
        offered.action;
      button.setAttribute("data-microtask-action", offered.action);
      button.setAttribute("data-microtask-warm", offered.warm ? "true" : "false");
      button.setAttribute("title", offered.basis);
    }
    var dismiss = document.querySelector("[data-microtask-dismiss]");
    if (dismiss) {
      dismiss.classList.toggle("hidden", !offered.predicted);
      dismiss.setAttribute("title", "Ignore predicted " + offered.action);
    }
    window.__microtaskLastOffer = offered;
    return offered;
  }

  function microtaskHistory() {
    try {
      var parsed = JSON.parse(localStorage.getItem("microtask-runs") || "[]");
      return Array.isArray(parsed) ? parsed : [];
    } catch (e) {
      return [];
    }
  }

  function recordMicrotaskRun(report) {
    var history = microtaskHistory();
    history.unshift(report);
    try {
      localStorage.setItem("microtask-runs", JSON.stringify(history.slice(0, 20)));
    } catch (e) {}
    window.__microtaskLast = report;
    setTimeout(renderMicrotaskOffer, 0);
    return report;
  }

  function runMicrotaskArm(action) {
    var arm = microtaskArm(action);
    var offered = microtaskOffered();
    if (arm && offered.predicted) {
      recordMicrotaskFeedback(
        offered.action, offered.surface,
        action === offered.action ? "confirmed" : "ignored"
      );
      microtaskPendingPredict = null;
    }
    if (!arm) {
      return Promise.resolve(recordMicrotaskRun({
        action: action, ok: false, ms: 0, surface: offered.surface,
        detail: "microtask action not allowed", at: new Date().toISOString()
      }));
    }
    var started = performance.now();
    if (action === "open_ask_ai") {
      var opened = overlayManager.open("ask-ai", { source: "microtask" });
      var panel = getChatPanel();
      var isOpen = !!(panel && isPanelOpen(panel));
      return Promise.resolve(recordMicrotaskRun({
        action: action, ok: opened !== false && isOpen,
        ms: Math.round(performance.now() - started),
        surface: offered.surface, allowed: arm.allowed,
        budgetMs: microtaskStats()[action].effectiveBudgetMs,
        declaredBudgetMs: arm.budgetMs,
        detail: isOpen ? "Ask AI panel open" : "Ask AI panel did not open",
        at: new Date().toISOString()
      }));
    }
    var url = apiUrl.replace("/api/ask-ai", "/api/surface-events/run");
    return fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ steps: [{ action: action }] })
    }).then(function (response) { return response.json(); }).then(function (report) {
      var step = (report.steps && report.steps[0]) || {};
      return recordMicrotaskRun({
        action: action, ok: report.ok === true,
        ms: Math.round(performance.now() - started),
        serverMs: typeof step.ms === "number" ? step.ms : null,
        surface: offered.surface, allowed: arm.allowed,
        budgetMs: microtaskStats()[action].effectiveBudgetMs,
        declaredBudgetMs: arm.budgetMs,
        detail: step.detail || report.final || report.error || "",
        at: new Date().toISOString()
      });
    }).catch(function (error) {
      return recordMicrotaskRun({
        action: action, ok: false,
        ms: Math.round(performance.now() - started),
        surface: offered.surface, allowed: arm.allowed,
        budgetMs: microtaskStats()[action].effectiveBudgetMs,
        declaredBudgetMs: arm.budgetMs,
        detail: error.message, at: new Date().toISOString()
      });
    });
  }

  function microtaskCommand(text) {
    var normalized = String(text || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim();
    if (/^(abre|abrir|open|show)\s+(o\s+|the\s+)?ask\s*ai$/.test(normalized)) {
      return runMicrotaskArm("open_ask_ai");
    }
    var arm = MICROTASK_CATALOG.find(function (item) {
      return normalized === item.action || normalized === item.action.replace(/_/g, " ");
    });
    if (arm) return runMicrotaskArm(arm.action);
    return Promise.resolve(recordMicrotaskRun({
      action: null, ok: false, ms: 0, surface: microtaskSurface(),
      detail: "microtask command not in catalog", at: new Date().toISOString()
    }));
  }

  window.__microtaskCatalog = MICROTASK_CATALOG;
  window.__microtaskOffered = renderMicrotaskOffer;
  window.__microtaskRun = runMicrotaskArm;
  window.__microtaskCommand = microtaskCommand;
  window.__microtaskHistory = microtaskHistory;
  window.__microtaskPredict = function () { return microtaskPredict(microtaskSurface()); };
  window.__microtaskFeedback = microtaskFeedback;
  window.__microtaskIgnore = microtaskIgnore;
  window.__microtaskStats = microtaskStats;
  window.__microtaskLessons = microtaskLessons;

  var emergencyState = { latched: false, at: null, source: null, count: 0, reset_pending: false };
  var emergencyActivity = { running: false, paused: false, cycles: 0, ring: 0 };
  var heartbeatBatteries = [];
  var heartbeatParts = [];
  var heartbeatControl = { state: "idle" };
  var heartbeatGame = { current: null, autoRotate: false, removed: [] };
  var emergencyResetArmedAt = 0;

  function emergencySomethingHappening() {
    return (
      emergencyActivity.running === true ||
      emergencyActivity.paused === true ||
      isLoading === true ||
      isWaitingForResponse === true
    );
  }

  function renderEmergencyStop() {
    var button = document.querySelector("button[data-emergency-stop]");
    if (!button) return emergencyState;
    var latched = emergencyState.latched === true;
    var active = latched || emergencySomethingHappening();
    button.disabled = false;
    button.setAttribute(
      "data-emergency-state",
      latched ? "latched" : active ? "active" : "idle"
    );
    button.setAttribute("data-emergency-cycles", String(emergencyActivity.cycles || 0));
    button.style.opacity = active ? "1" : "0.7";
    button.style.cursor = "pointer";
    button.setAttribute("aria-pressed", latched ? "true" : "false");
    button.setAttribute(
      "aria-label",
      latched ? "Emergency stop latched. Press again to reset." : "Emergency stop"
    );
    button.title = latched
      ? "EMERGENCY STOP latched. Opens the emergency panel inside Ask AI; reset is the round button inside and never restarts the machine."
      : active
        ? "Emergency stop panel: something is running (cycle " +
          (emergencyActivity.cycles || 0) +
          "). Opens inside Ask AI; the round button inside latches it stopped."
        : "Emergency stop panel: opens inside Ask AI. The round button inside activates only when a run is happening.";
    button.textContent = "STOP";
    button.style.background = latched ? "#7f1d1d" : active ? "#b91c1c" : "#6b7280";
    document.documentElement.setAttribute(
      "data-emergency-stop",
      latched ? "latched" : "ready"
    );
    return emergencyState;
  }

  function emergencyRequest(action, extra) {
    var url = apiUrl.replace("/api/ask-ai", "/api/v1/mission-control/actions");
    var payload = { action: action, source: "ask_ai" };
    if (extra) Object.keys(extra).forEach(function (k) { payload[k] = extra[k]; });
    return fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(payload)
    }).then(function (response) { return response.json(); }).then(function (body) {
      var heartbeat = body.heartbeat || (body.overview && body.overview.heartbeat) || {};
      if (heartbeat.emergency) emergencyState = heartbeat.emergency;
      emergencyActivity = {
        running: heartbeat.running === true,
        paused: heartbeat.paused === true,
        cycles: heartbeat.cycles || 0,
        ring: heartbeat.ring || 0
      };
      heartbeatBatteries = heartbeat.batteries || [];
      heartbeatParts = heartbeat.parts || [];
      heartbeatControl = heartbeat.control || heartbeatControl;
      heartbeatGame = { current: heartbeat.current_game || null, autoRotate: heartbeat.auto_rotate === true, removed: heartbeat.removed_batteries || [], chamber: heartbeat.fusion_chamber || null };
      emergencyPending = false;
      if (body.emergency) emergencyNotice = body.emergency;
      window.__emergencyLast = body;
      renderEmergencyStop();
      return body;
    });
  }

  function emergencyStop() {
    cancelCurrentWork(getChatPanel());
    return emergencyRequest("emergency_stop");
  }

  function emergencyResetRequest() {
    return emergencyRequest("emergency_reset_request");
  }

  function emergencyReset() {
    return emergencyRequest("emergency_reset");
  }

  function heartbeatPause() {
    return emergencyRequest("heartbeat_pause");
  }

  function heartbeatSelfStop() {
    return emergencyRequest("heartbeat_self_stop");
  }

  function heartbeatContinue() {
    return emergencyRequest("heartbeat_start");
  }

  function cartridgeAction(action, extra) {
    return emergencyRequest(action, extra).then(showEmergencyHmi, showEmergencyHmi);
  }

  function refreshEmergencyStop() {
    var url = apiUrl.replace("/api/ask-ai", "/api/v1/mission-control");
    return fetch(url).then(function (response) { return response.json(); }).then(function (body) {
      if (body.heartbeat && body.heartbeat.emergency) {
        emergencyState = body.heartbeat.emergency;
      }
      if (body.heartbeat) {
        emergencyActivity = {
          running: body.heartbeat.running === true,
          paused: body.heartbeat.paused === true,
          cycles: body.heartbeat.cycles || 0,
          ring: body.heartbeat.ring || 0
        };
        heartbeatBatteries = body.heartbeat.batteries || [];
        heartbeatParts = body.heartbeat.parts || [];
        heartbeatControl = body.heartbeat.control || heartbeatControl;
        heartbeatGame = { current: body.heartbeat.current_game || null, autoRotate: body.heartbeat.auto_rotate === true, removed: body.heartbeat.removed_batteries || [], chamber: body.heartbeat.fusion_chamber || null };
      }
      renderEmergencyStop();
      return emergencyState;
    }).catch(function () { return renderEmergencyStop(); });
  }


  var emergencyNotice = null;
  var emergencyAcknowledged = false;
  var emergencyPending = false;

  function emergencyOptionsHost(panel) {
    var modes = panel.querySelector("#ask-ai-modes");
    if (!modes) return null;
    var node = modes;
    while (node.parentElement && !node.parentElement.querySelector("#ask-ai-question")) {
      node = node.parentElement;
    }
    node.setAttribute("data-emergency-options", "");
    return node;
  }

  function emergencyHmi() {
    var panel = getChatPanel();
    if (!panel) return null;
    var hmi = panel.querySelector("[data-emergency-hmi]");
    if (hmi) return hmi;
    hmi = document.createElement("div");
    hmi.setAttribute("data-emergency-hmi", "");
    hmi.setAttribute("role", "alertdialog");
    hmi.setAttribute("aria-label", "Emergency stop panel");
    hmi.style.cssText =
      "display:none;width:100%;max-width:100%;box-sizing:border-box;max-height:46vh;overflow-y:auto;overflow-x:hidden;padding:12px 16px;flex-direction:column;align-items:center;gap:10px;text-align:center;white-space:normal;word-break:break-word";
    var options = emergencyOptionsHost(panel);
    if (options && options.parentElement) {
      options.parentElement.insertBefore(hmi, options);
    } else {
      panel.appendChild(hmi);
    }
    return hmi;
  }

  function emergencySlotRows(kind, max) {
    var recipients =
      emergencyNotice && emergencyNotice.recipients ? emergencyNotice.recipients : [];
    var rows = "";
    for (var slot = 1; slot <= max; slot += 1) {
      var found = null;
      recipients.forEach(function (recipient) {
        if (recipient.kind === kind && recipient.slot === slot) found = recipient;
      });
      rows +=
        '<div style="display:flex;justify-content:space-between;gap:8px;padding:6px 8px;border:1px solid var(--ds-gray-alpha-400);border-radius:8px;font-size:12px">' +
        "<span>" + kind + " " + slot + "</span><strong>" +
        (found ? "stop notice recorded" : "empty") +
        "</strong></div>";
    }
    return rows;
  }

  function batteryRows() {
    if (!heartbeatBatteries.length) return "";
    var style = "<style>" +
      "@keyframes cartridgePulse{0%,100%{opacity:1}50%{opacity:.45}}" +
      "@keyframes cartridgeCharge{0%{background-position:0 0}100%{background-position:24px 0}}" +
      "@keyframes cartridgeBall{0%,100%{transform:translateX(0)}50%{transform:translateX(14px)}}" +
      "@keyframes cartridgeBreathe{0%,100%{transform:scale(1)}50%{transform:scale(1.06)}}" +
      ".cartridge-fill{background-image:repeating-linear-gradient(45deg,rgba(255,255,255,.35) 0 6px,transparent 6px 12px);animation:cartridgeCharge .8s linear infinite}" +
      ".cartridge-playing{animation:cartridgePulse .6s ease-in-out infinite}" +
      ".cartridge-breathing{animation:cartridgeBreathe 1.6s ease-in-out infinite}" +
      ".cartridge-ball{display:inline-block;width:8px;height:8px;border-radius:50%;background:#fff;animation:cartridgeBall .6s ease-in-out infinite}" +
      "</style>";
    var rows = heartbeatBatteries.map(function (b) {
      var charge = typeof b.charge === "number" ? b.charge : 0;
      var motion = b.motion || (charge === 100 ? "ready" : "fault");
      var cls = motion === "playing" ? " cartridge-playing" : motion === "breathing" ? " cartridge-breathing" : "";
      return '<div data-battery="' + escapeHtml(b.name || "") + '" data-battery-motion="' + escapeHtml(motion) +
        '" data-battery-active="' + (b.active ? "true" : "false") + '" title="' +
        escapeHtml((b.family || "") + "/" + (b.name || "") + " " + charge + "% " + motion +
          " power " + (b.power || 0) + " tier " + (b.tier || 1)) +
        '" style="display:flex;align-items:center;gap:6px;font-size:11px' +
        (b.active ? ";outline:2px solid #22c55e;border-radius:6px;padding:2px" : "") + '">' +
        '<span style="width:26px;height:12px;border:2px solid currentColor;border-radius:3px;position:relative;display:inline-block;flex-shrink:0">' +
        '<span class="cartridge-fill' + cls + '" style="position:absolute;left:1px;top:1px;bottom:1px;width:' +
        Math.max(0, Math.min(100, charge)) + '%;background-color:' + (charge === 100 ? "#22c55e" : "#b91c1c") + '"></span></span>' +
        (b.active && motion === "playing" ? '<span class="cartridge-ball"></span>' : "") +
        "<span>" + escapeHtml(b.name || "") + " <small>p" + (b.power || 0) + "/t" + (b.tier || 1) + "</small></span>" +
        '<button type="button" data-battery-play="' + escapeHtml(b.name || "") + '" title="Seat this cartridge" style="margin-left:auto;cursor:pointer">Play</button>' +
        (b.name === "mission-heartbeat" ? "" :
          '<button type="button" data-battery-remove="' + escapeHtml(b.name || "") + '" title="Remove this cartridge, file kept for restore" style="cursor:pointer">Remove</button>') +
        "</div>";
    }).join("");
    var removed = (heartbeatGame.removed || []).map(function (r) {
      return '<button type="button" data-battery-restore="' + escapeHtml(r.name || "") +
        '" title="Restore removed cartridge" style="cursor:pointer">Restore ' + escapeHtml(r.name || "") + "</button>";
    }).join(" ");
    var parts = heartbeatParts.map(function (part) {
      return '<span data-part="' + escapeHtml(part.file || "") + '" title="' +
        escapeHtml((part.role || "") + " " + (part.hash || "missing")) + '">' +
        escapeHtml((part.file || "").replace(".md", "")) + "</span>";
    }).join(" · ");
    return '<div data-heartbeat-batteries="" style="width:100%;text-align:left;border:1px solid var(--ds-gray-alpha-400);border-radius:10px;padding:10px">' + style +
      '<div style="font-weight:700;font-size:12px;margin-bottom:6px">CARTRIDGES - GAMES ' +
      heartbeatBatteries.filter(function (b) { return b.charge === 100; }).length + "/" + heartbeatBatteries.length +
      " READY" + (heartbeatGame.current ? " - SEATED: " + escapeHtml(heartbeatGame.current) : "") + "</div>" +
      '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px">' +
      '<button type="button" data-battery-next="" style="cursor:pointer">Next game</button>' +
      '<button type="button" data-battery-auto-rotate="" aria-pressed="' + (heartbeatGame.autoRotate ? "true" : "false") +
      '" style="cursor:pointer">Auto-rotate ' + (heartbeatGame.autoRotate ? "on" : "off") + "</button>" +
      '<button type="button" data-battery-create="" style="cursor:pointer">New knowledge test</button>' +
      '<button type="button" data-battery-fuse="" title="Fuse seated cartridge with the next ready one in the capacity-two chamber" style="cursor:pointer">Fuse seated + next</button>' +
      '<button type="button" data-battery-powerup="" title="Cycle fusion powerup level 0 to 6" style="cursor:pointer">Powerup ' + (heartbeatGame.powerup || 0) + "</button>" +
      (heartbeatGame.chamber && heartbeatGame.chamber.name ?
        '<button type="button" data-battery-fusion-speedup="' + escapeHtml(heartbeatGame.chamber.name) + '" style="cursor:pointer">Speedup fusion</button>' +
        '<button type="button" data-battery-collect-fusion="' + escapeHtml(heartbeatGame.chamber.name) + '" style="cursor:pointer">Collect fusion</button>' +
        '<span data-fusion-chamber="">Chamber 2/2 ' + escapeHtml(heartbeatGame.chamber.name) + " order " + (heartbeatGame.chamber.target_order || 0) + " " + escapeHtml(heartbeatGame.chamber.state || "") + "</span>" : "") +
      "</div>" +
      '<div style="display:grid;grid-template-columns:1fr;gap:4px">' + rows + "</div>" +
      (removed ? '<div style="margin-top:8px;font-size:11px">' + removed + "</div>" : "") +
      (parts ? '<div data-heartbeat-parts="" style="margin-top:8px;font-size:11px">PARTS: ' + parts + "</div>" : "") +
      "</div>";
  }

  function renderEmergencyHmi() {
    var hmi = emergencyHmi();
    if (!hmi) return;
    var latched = emergencyState.latched === true;
    var external =
      emergencyNotice && typeof emergencyNotice.external_recipients === "number"
        ? emergencyNotice.external_recipients
        : 0;
    var internal =
      emergencyNotice && typeof emergencyNotice.internal_recipients === "number"
        ? emergencyNotice.internal_recipients
        : 0;
    var paused = emergencyActivity.paused === true && !latched;
    var running = emergencyActivity.running === true && !latched && !paused;
    hmi.innerHTML =
      '<div data-emergency-alarm="" style="width:100%;padding:10px;border-radius:10px;background:' +
      (latched ? "#7f1d1d" : paused ? "#854d0e" : running ? "#14532d" : "#374151") +
      ';color:#fff;font-weight:700;letter-spacing:.06em">' +
      (latched
        ? emergencyState.reset_pending === true
          ? "SURE? RESET REQUESTED AND RECORDED - PRESS RED AGAIN TO RESET"
          : emergencyAcknowledged
            ? "ALARM ACKNOWLEDGED - STOP STILL LATCHED"
            : "ALARM - EMERGENCY STOP LATCHED"
        : paused
          ? "PAUSED - YELLOW HOLD, GREEN CONTINUES FROM HERE"
          : emergencyPending
            ? "EMERGENCY STOP REQUESTED"
            : running
              ? "RUNNING - GREEN CONTINUING, YELLOW PAUSES, RED LATCHES STOP"
              : "IDLE - GREEN STARTS, YELLOW PAUSES A RUN, RED LATCHES STOP") +
      "</div>" +
      '<div data-heartbeat-controls="" style="display:flex;gap:10px;justify-content:center;align-items:center;width:100%">' +
      '<button type="button" data-heartbeat-continue="" ' +
      (latched || running ? "disabled " : "") +
      'aria-pressed="' + (running ? "true" : "false") +
      '" title="' +
      (latched
        ? "Reset the red stop first; green never overrides a latched stop."
        : running
          ? "Already continuing."
          : paused
            ? "Green continue: resumes from the paused ring, piston and cycle."
            : "Green start: starts the tunnel machine.") +
      '" style="width:84px;height:84px;flex-shrink:0;border:6px solid #052e16;background:' +
      (running ? "#16a34a" : latched ? "#6b7280" : "#22c55e") +
      ';color:#fff;font-size:13px;font-weight:800;letter-spacing:.04em;cursor:pointer;border-radius:50%">' +
      (paused ? "CONTINUE" : "START") +
      "</button>" +
      '<button type="button" data-heartbeat-pause="" ' +
      (!running ? "disabled " : "") +
      'aria-pressed="' + (paused ? "true" : "false") +
      '" title="' +
      (paused
        ? "Paused. Green continues from here; nothing is latched."
        : running
          ? "Yellow pause: holds the machine at this ring, piston and cycle without latching."
          : "Yellow pause activates only while a run is happening.") +
      '" style="width:84px;height:84px;flex-shrink:0;border:6px solid #713f12;background:' +
      (paused ? "#eab308" : running ? "#facc15" : "#6b7280") +
      ';color:#fff;font-size:14px;font-weight:800;letter-spacing:.06em;cursor:pointer;border-radius:50%">' +
      "PAUSE" +
      "</button>" +
      '<button type="button" data-emergency-central="" ' +
      (!latched && !emergencyPending && !emergencySomethingHappening() ? "disabled " : "") +
      'aria-pressed="' +
      (latched ? "true" : "false") +
      '" title="' +
      (latched
        ? emergencyState.reset_pending === true
          ? "SURE? First reset output sent and recorded. Press again to confirm reset; reset never restarts the machine."
          : "Press red to request reset: first output asks SURE?, second press confirms. Reset never restarts the machine."
        : "Round red emergency button: warning output is sent and recorded first, then the stop latches.") +
      '" style="width:84px;height:84px;flex-shrink:0;border:6px solid #450a0a;background:' +
      (latched || emergencySomethingHappening() ? "#b91c1c" : "#6b7280") +
      ';color:#fff;font-size:16px;font-weight:800;letter-spacing:.08em;cursor:pointer;border-radius:50%">' +
      (latched && emergencyState.reset_pending === true ? "SURE?" : "STOP") +
      "</button>" +
      "</div>" +
      batteryRows() +
      '<div style="font-size:13px;line-height:20px">' +
      "First out: <strong>" + escapeHtml(emergencyState.source || "owner") + "</strong>" +
      (emergencyState.at ? " at " + escapeHtml(emergencyState.at) : "") +
      " - stop count " + (emergencyState.count || 0) + "<br>" +
      "Ring " + ((emergencyActivity.ring || 0) + 1) +
      ", cycle " + (emergencyActivity.cycles || 0) +
      ", state " + (latched ? "emergency stopped" : paused ? "paused" : running ? "running" : "stopped") +
      "</div>" +
      '<div style="width:100%;display:grid;grid-template-columns:1fr 1fr;gap:12px;text-align:left">' +
      '<div><div style="font-weight:700;font-size:12px;margin-bottom:6px">EXTERNAL ' +
      external + "/4</div>" + emergencySlotRows("external", 4) + "</div>" +
      '<div><div style="font-weight:700;font-size:12px;margin-bottom:6px">INTERNAL ' +
      internal + "/1</div>" + emergencySlotRows("internal", 1) + "</div>" +
      "</div>" +
      '<div style="width:100%;text-align:left;font-size:12px;line-height:19px;border:1px solid var(--ds-gray-alpha-400);border-radius:10px;padding:10px">' +
      "<strong>Safe state</strong><br>" +
      "Green continue/start, yellow pause, red stop latched<br>" +
      "Paused holds ring, piston and cycle; green resumes from there<br>" +
      "Heartbeat stopped and latched: " + (latched ? "yes" : "reset") + "<br>" +
      "No advance, no code improvement while paused or latched<br>" +
      "Pause and latch survive closing and reopening the application<br>" +
      "Acknowledge silences the alarm only; reset is separate; green is separate again" +
      "</div>" +
      '<div style="display:flex;gap:8px;flex-wrap:wrap;justify-content:center">' +
      (latched && !emergencyAcknowledged
        ? '<button type="button" data-emergency-acknowledge="" style="height:32px;padding:0 14px;border-radius:8px;cursor:pointer">Acknowledge</button>'
        : "") +
      '<button type="button" data-heartbeat-self-stop="" style="height:32px;padding:0 14px;border-radius:8px;cursor:pointer">Self-stop to idle</button>' +
      '<button type="button" data-emergency-return="" style="height:32px;padding:0 14px;border-radius:8px;cursor:pointer">Return to chat</button>' +
      "</div>";
  }

  function showEmergencyHmi() {
    var panel = getChatPanel();
    var hmi = emergencyHmi();
    if (!panel || !hmi) return;
    panel.setAttribute("data-emergency-hmi-open", "true");
    renderEmergencyHmi();
    hmi.style.display = "flex";
    var options = emergencyOptionsHost(panel);
    if (options) options.style.display = "none";
  }

  function hideEmergencyHmi() {
    var panel = getChatPanel();
    var hmi = emergencyHmi();
    if (!panel || !hmi) return;
    hmi.style.display = "none";
    panel.removeAttribute("data-emergency-hmi-open");
    var options = emergencyOptionsHost(panel);
    if (options) options.style.display = "";
  }

  window.__emergencyHmi = showEmergencyHmi;
  window.__emergencyHmiHide = hideEmergencyHmi;

  document.addEventListener("click", function (event) {
    var target = event.target;
    if (!target || !target.closest) return;
    var panel = getChatPanel();
    if (!panel || !panel.contains(target)) return;
    if (target.closest("button[data-emergency-stop]")) {
      event.preventDefault();
      event.stopPropagation();
      showEmergencyHmi();
      refreshEmergencyStop().then(showEmergencyHmi, showEmergencyHmi);
      return;
    }
    if (target.closest("[data-heartbeat-continue]")) {
      event.preventDefault();
      event.stopPropagation();
      heartbeatContinue().then(showEmergencyHmi, showEmergencyHmi);
      return;
    }
    if (target.closest("[data-heartbeat-pause]")) {
      event.preventDefault();
      event.stopPropagation();
      heartbeatPause().then(showEmergencyHmi, showEmergencyHmi);
      return;
    }
    if (target.closest("[data-emergency-central]")) {
      event.preventDefault();
      event.stopPropagation();
      if (!emergencyState.latched && !emergencyPending) {
        emergencyResetArmedAt = 0;
        emergencyAcknowledged = false;
        emergencyPending = true;
        renderEmergencyHmi();
        emergencyStop().then(showEmergencyHmi, function () {
          emergencyPending = false;
          showEmergencyHmi();
        });
      } else if (emergencyState.latched) {
        if (emergencyState.reset_pending === true) {
          emergencyResetArmedAt = 0;
          emergencyReset().then(showEmergencyHmi, showEmergencyHmi);
        } else {
          emergencyResetArmedAt = Date.now();
          emergencyResetRequest().then(showEmergencyHmi, showEmergencyHmi);
        }
      }
      return;
    }
    if (target.closest("[data-heartbeat-self-stop]")) {
      event.preventDefault();
      event.stopPropagation();
      heartbeatSelfStop().then(showEmergencyHmi, showEmergencyHmi);
      return;
    }
    var playBtn = target.closest("[data-battery-play]");
    if (playBtn) { event.preventDefault(); event.stopPropagation(); cartridgeAction("heartbeat_play_game", { game: playBtn.getAttribute("data-battery-play") }); return; }
    var removeBtn = target.closest("[data-battery-remove]");
    if (removeBtn) { event.preventDefault(); event.stopPropagation(); cartridgeAction("heartbeat_remove_battery", { name: removeBtn.getAttribute("data-battery-remove") }); return; }
    var restoreBtn = target.closest("[data-battery-restore]");
    if (restoreBtn) { event.preventDefault(); event.stopPropagation(); cartridgeAction("heartbeat_restore_battery", { name: restoreBtn.getAttribute("data-battery-restore") }); return; }
    if (target.closest("[data-battery-next]")) { event.preventDefault(); event.stopPropagation(); cartridgeAction("heartbeat_next_game", {}); return; }
    if (target.closest("[data-battery-auto-rotate]")) { event.preventDefault(); event.stopPropagation(); cartridgeAction("heartbeat_auto_rotate", { enabled: !heartbeatGame.autoRotate }); return; }
    if (target.closest("[data-battery-create]")) {
      event.preventDefault(); event.stopPropagation();
      cartridgeAction("heartbeat_create_game", { name: "knowledge-test-" + Date.now().toString(36) });
      return;
    }
    if (target.closest("[data-battery-powerup]")) {
      event.preventDefault(); event.stopPropagation();
      heartbeatGame.powerup = ((heartbeatGame.powerup || 0) + 1) % 7;
      renderEmergencyHmi();
      return;
    }
    var speedupBtn = target.closest("[data-battery-fusion-speedup]");
    if (speedupBtn) { event.preventDefault(); event.stopPropagation(); cartridgeAction("heartbeat_fusion_speedup", { name: speedupBtn.getAttribute("data-battery-fusion-speedup") }); return; }
    var collectBtn = target.closest("[data-battery-collect-fusion]");
    if (collectBtn) { event.preventDefault(); event.stopPropagation(); cartridgeAction("heartbeat_collect_fusion", { name: collectBtn.getAttribute("data-battery-collect-fusion") }); return; }
    if (target.closest("[data-battery-fuse]")) {
      event.preventDefault(); event.stopPropagation();
      var ready = heartbeatBatteries.filter(function (b) { return b.charge === 100 && !b.excluded_from_fusion; });
      var first = ready.filter(function (b) { return b.active; })[0] || ready[0];
      var second = ready.filter(function (b) { return first && b.name !== first.name; })[0];
      if (first && second) cartridgeAction("heartbeat_fuse_batteries", { first: first.name, second: second.name, powerup_level: heartbeatGame.powerup || 0 });
      return;
    }
    if (target.closest("[data-emergency-acknowledge]")) {
      event.preventDefault();
      event.stopPropagation();
      emergencyAcknowledged = true;
      renderEmergencyHmi();
      return;
    }
    if (target.closest("[data-emergency-return]")) {
      event.preventDefault();
      event.stopPropagation();
      hideEmergencyHmi();
    }
  }, true);

  window.__heartbeatPause = heartbeatPause;
  window.__heartbeatContinue = heartbeatContinue;
  window.__emergencyStop = emergencyStop;
  window.__emergencyReset = emergencyReset;
  window.__emergencyResetRequest = emergencyResetRequest;
  window.__emergencyState = function () { return emergencyState; };
  window.__emergencyActivity = function () { return emergencyActivity; };
  window.__emergencyRefresh = refreshEmergencyStop;
  setTimeout(refreshEmergencyStop, 0);
  setInterval(refreshEmergencyStop, 5000);

  window.__microtaskRank = microtaskRank;
  window.addEventListener("popstate", function () { setTimeout(renderMicrotaskOffer, 0); });
  document.addEventListener("click", function () { setTimeout(renderMicrotaskOffer, 0); }, true);
  if ("MutationObserver" in window) {
    new MutationObserver(function () { renderMicrotaskOffer(); }).observe(document.documentElement, {
      attributes: true, attributeFilter: ["data-panel-page"], subtree: true
    });
  }
  setTimeout(renderMicrotaskOffer, 0);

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
      var currentPanel = getChatPanel();
      if (currentPanel) panel = currentPanel;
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

      var microtaskDismiss = target.closest("[data-microtask-dismiss]");
      if (microtaskDismiss && panel.contains(microtaskDismiss)) {
        event.preventDefault();
        microtaskIgnore();
        return;
      }

      var microtaskOffer = target.closest("[data-microtask-offer]");
      if (microtaskOffer && panel.contains(microtaskOffer)) {
        event.preventDefault();
        runMicrotaskArm(microtaskOffer.getAttribute("data-microtask-action") || microtaskOffered().action);
        return;
      }

      var modelTab = target.closest("[data-ask-ai-model]");
      if (modelTab && panel.contains(modelTab)) {
        event.preventDefault();
        selectModel(panel, modelTab.getAttribute("data-ask-ai-model"));
        return;
      }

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
          missionEvent = { objective: runItem.objective, known: runItem.known || "", toDiscover: runItem.toDiscover || "", marker: runItem.marker || "[CONTINUE]", maxCycles: runItem.surface.length, step: 1, state: "waiting response", draft: null, retries: 0, surface: runItem.surface, name: runItem.name, family: runItem.family };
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
