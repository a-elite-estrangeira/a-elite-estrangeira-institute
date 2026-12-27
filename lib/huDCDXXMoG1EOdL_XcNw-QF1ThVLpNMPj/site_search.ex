defmodule AEliteEstrangeiraWeb.SiteSearch do
  @moduledoc """
  Academy command search dialog. Server-owned: there is no JavaScript source file for
  this script. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as RouteState and AgentMd.

  The script below is the byte-equivalent (LF-normalized) section
  06-academy-command.js, formerly extracted from the site bundle. The root
  layout loads UiOverlayManager before this module, so
  window.UIOverlayManager is already defined when this section
  captures and registers with it.
  """

  @raw ~S"""
  /* 06-academy-command.js */
  (function () {
    var portalId = "academy-command-menu";
    var launcherSelector = ".cmdklaunch_launcher__f9k1l";
    var overlayManager = window.UIOverlayManager;

    function normalize(text) {
      return (text || "").replace(/\s+/g, " ").trim();
    }

    function getCourses() {
      var seen = new Set();
      return Array.from(document.querySelectorAll('a[href^="/academy/"]'))
        .map(function (link) {
          var title = normalize(link.querySelector("h3") && link.querySelector("h3").textContent);
          var description = normalize(link.querySelector("p") && link.querySelector("p").textContent);
          var href = link.getAttribute("href");

          if (!title || !description || !href || seen.has(href)) {
            return null;
          }

          seen.add(href);
          return {
            title: title,
            description: description,
            href: href,
            value: ("static-" + title + description).toLowerCase(),
          };
        })
        .filter(Boolean);
    }

    function createElement(tagName, attributes, text) {
      var element = document.createElement(tagName);

      Object.keys(attributes || {}).forEach(function (name) {
        element.setAttribute(name, attributes[name]);
      });

      if (text) {
        element.textContent = text;
      }

      return element;
    }

    function selectItem(root, selectedItem) {
      Array.from(root.querySelectorAll("[cmdk-item]")).forEach(function (item) {
        var isSelected = item === selectedItem;

        item.setAttribute("aria-selected", isSelected ? "true" : "false");

        if (isSelected) {
          item.setAttribute("data-selected", "true");
        } else {
          item.removeAttribute("data-selected");
        }
      });
    }

    function createCourseItem(course, index) {
      var item = createElement("div", {
        class: "style_item__flc5Q w-full mb-3 text-left hover:bg-(--ds-gray-alpha-100) transition-colors",
        "cmdk-item": "",
        "data-course-item": "",
        role: "option",
        "data-value": course.value,
        "aria-selected": index === 0 ? "true" : "false",
      });

      if (index === 0) {
        item.setAttribute("data-selected", "true");
      }

      var content = createElement("div", {
        class: "flex flex-col gap-2 rounded-md p-3",
      });
      var title = createElement("div", {
        class: "text-base font-semibold text-(--ds-gray-1000)",
      }, course.title);
      var description = createElement("p", {
        class: "text-sm text-(--ds-gray-700) line-clamp-3",
      }, course.description);

      content.appendChild(title);
      content.appendChild(description);
      item.appendChild(content);

      item.addEventListener("click", function () {
        window.location.href = course.href;
      });
      item.addEventListener("mouseenter", function () {
        var root = item.closest('[role="dialog"]');

        if (root) {
          selectItem(root, item);
        }
      });

      return item;
    }

    function createShortQueryItem() {
      return createElement("div", {
        class: "style_item__flc5Q",
        "cmdk-item": "",
        "data-short-query-item": "",
        role: "option",
        "data-value": "static-digite pelo menos 3 caracteres para pesquisar",
        "aria-selected": "false",
      }, "Digite pelo menos 3 caracteres para pesquisar");
    }

    function updateResults(root) {
      var input = root.querySelector("[cmdk-input]");
      var list = root.querySelector("[cmdk-list]");
      var courseGroup = root.querySelector("[data-course-group]");
      var shortQueryItem = root.querySelector("[data-short-query-item]");
      var items = Array.from(root.querySelectorAll("[data-course-item]"));
      var query = normalize(input.value).toLowerCase();
      var aiButton = root.querySelector("[data-academy-ai]");
      if (aiButton) aiButton.hidden = query.length < 3;
      var selected = false;
      var visibleCount = 0;

      if (query.length > 0 && query.length < 3) {
        if (courseGroup) {
          courseGroup.hidden = true;
        }

        if (shortQueryItem) {
          shortQueryItem.hidden = false;
          selectItem(root, shortQueryItem);
        }

        items.forEach(function (item) {
          item.hidden = true;
          item.removeAttribute("data-selected");
          item.setAttribute("aria-selected", "false");
        });

        list.style.setProperty("--cmdk-list-height", "40.0px");
        return;
      }

      if (courseGroup) {
        courseGroup.hidden = false;
      }

      if (shortQueryItem) {
        shortQueryItem.hidden = true;
        shortQueryItem.removeAttribute("data-selected");
        shortQueryItem.setAttribute("aria-selected", "false");
      }

      items.forEach(function (item) {
        var isVisible = !query || item.getAttribute("data-value").indexOf(query) !== -1;
        item.hidden = !isVisible;
        item.removeAttribute("data-selected");
        item.setAttribute("aria-selected", "false");

        if (isVisible) {
          visibleCount += 1;
        }

        if (isVisible && !selected) {
          selectItem(root, item);
          selected = true;
        }
      });

      list.style.setProperty("--cmdk-list-height", Math.max(60, visibleCount * 106) + "px");
    }

    async function askAiFromSearch(root) {
      var input = root.querySelector("[cmdk-input]");
      var answer = root.querySelector("[data-academy-ai-answer]");
      var button = root.querySelector("[data-academy-ai]");
      var query = normalize(input && input.value);
      if (!answer || query.length < 3) return;
      answer.hidden = false;
      answer.innerHTML = "<strong>Avaliação assistida por IA</strong>Analisando a consulta…";
      if (button) button.disabled = true;
      try {
        var response = await fetch("/api/ask-ai", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ messages: [{ role: "user", content: query }], courses: getCourses() }),
        });
        var body = await response.json().catch(function () { return {}; });
        if (!response.ok) throw new Error(body.error || "Falha ao consultar a IA.");
        answer.textContent = "";
        var title = createElement("strong", {}, "Avaliação assistida por IA");
        answer.appendChild(title);
        answer.appendChild(document.createTextNode(body.content || "Sem resposta disponível."));
      } catch (error) {
        answer.textContent = "";
        var errorTitle = createElement("strong", {}, "IA indisponível");
        answer.appendChild(errorTitle);
        answer.appendChild(document.createTextNode(error.message || "Não foi possível concluir a consulta."));
      } finally { if (button) button.disabled = false; }
    }

    function closeMenu() {
      var portal = document.getElementById(portalId);

      if (portal) {
        portal.remove();
      }

      return true;
    }

    function isMobileViewport() {
      return window.matchMedia("(max-width: 600px)").matches;
    }

    function openMenu() {
      closeMenu();

      var courses = getCourses();
      var isMobile = isMobileViewport();
      var labelId = isMobile ? "_r_2p_" : "_r_u_";
      var inputId = isMobile ? "_r_2q_" : "_r_v_";
      var listId = isMobile ? "_r_2o_" : "_r_t_";
      var groupId = isMobile ? "_r_2u_" : "_r_13_";
      var portal = createElement("div", { id: portalId });

      var overlay = isMobile
        ? createElement("div", {
            "data-state": "open",
            class: "new-dialog_overlay___0a9q new-dialog_open__DTLMi new-dialog_notSafari__UQu2r",
            style: "--animation-duration: 300ms; --curve: cubic-bezier(0.32, 0.72, 0, 1); pointer-events: auto;",
            "data-aria-hidden": "true",
            "aria-hidden": "true",
          })
        : createElement("div", {
            "data-state": "open",
            "cmdk-overlay": "",
            "geist-overlay": "",
            style: "pointer-events: auto;",
            "data-aria-hidden": "true",
            "aria-hidden": "true",
          });

      var dialog = isMobile
        ? createElement("div", {
            role: "dialog",
            id: "radix-_r_2l_",
            "aria-describedby": "radix-_r_2n_",
            "aria-labelledby": "radix-_r_2m_",
            "data-state": "open",
            "data-vaul-drawer-direction": "bottom",
            "data-vaul-drawer": "",
            "data-vaul-delayed-snap-points": "false",
            "data-vaul-snap-points": "false",
            "data-vaul-custom-container": "false",
            "data-vaul-animate": "true",
            class: "new-dialog_drawer__ykt7Q geist-dialog",
            tabindex: "-1",
            style: "height: 80vh; pointer-events: auto;",
          })
        : createElement("div", {
            role: "dialog",
            id: "radix-_r_q_",
            "aria-describedby": "radix-_r_s_",
            "aria-labelledby": "radix-_r_r_",
            "data-state": "open",
            "aria-label": "Menu global de comandos",
            "cmdk-dialog": "",
            "geist-dialog": "",
            tabindex: "-1",
            style: "pointer-events: auto;",
          });

      dialog.innerHTML =
        (isMobile
          ? '<div class="new-dialog_inner__FYIY1 tailwind" style="height: 100%; display: flex; flex-direction: column; overflow: hidden;"><div cmdk-root="" style="height: 100%; display: flex; flex-direction: column; min-height: 0;">'
          : '<h2 id="radix-_r_r_" class="sr-only">Menu de comandos</h2>' +
            '<p id="radix-_r_s_" class="sr-only">Use o menu de comandos para navegar.</p>' +
            '<div data-testid="cmdk/root" cmdk-root="">') +
        '<label cmdk-label="" for="' + inputId + '" id="' + labelId + '" style="position: absolute; width: 1px; height: 1px; padding: 0px; margin: -1px; overflow: hidden; clip: rect(0px, 0px, 0px, 0px); white-space: nowrap; border-width: 0px;">Menu global de comandos</label>' +
        '<div class="style_topSection__VAC9w"' + (isMobile ? ' style="position: sticky; top: 0; z-index: 2; flex: 0 0 auto;"' : '') + '><div class="style_inputWrapper__U5UlZ">' +
        '<input class="style_input__t1XJR" placeholder="O que você está procurando?" aria-autocomplete="list" aria-controls="' + listId + '" aria-expanded="true" aria-labelledby="' + labelId + '" autocomplete="off" autocorrect="off" cmdk-input="" id="' + inputId + '" role="combobox" spellcheck="false" type="text" value="">' +
        '<button class="academy-ai-query-button" data-academy-ai type="button" hidden aria-label="Perguntar à IA sobre esta busca" title="Perguntar à IA"><img src="/favicon.png" alt=""></button>' +
        '<button class="style_escButton__v426S" type="button">Esc</button>' +
        '</div><div class="academy-ai-query-answer" data-academy-ai-answer hidden></div></div>' +
        '<div class="uncontained tailwind tailwind-no-preflight h-full cmdk_cmdk__uyUyV"' + (isMobile ? ' style="flex: 1 1 auto; min-height: 0; overflow: hidden;"' : '') + '>' +
        '<div class="style_list__P7QQw" aria-label="Sugestões" aria-labelledby="' + inputId + '" cmdk-list="" id="' + listId + '" role="listbox"' + (isMobile ? ' style="height: 100%; max-height: none; overflow-y: auto;"' : '') + '>' +
        '<div cmdk-list-sizer=""><div class="style_group__zRcxf" cmdk-group="" role="presentation" data-group-id="' + (isMobile ? "_r_2r_" : "_r_10_") + '" data-value=""><div data-short-query-items="" cmdk-group-items="" role="group"></div></div>' +
        '<div class="style_group__zRcxf" data-course-group="" cmdk-group="" role="presentation" data-group-id="' + (isMobile ? "_r_2t_" : "_r_12_") + '" data-value="recommended courses">' +
        '<div class="flex items-center justify-between gap-3" cmdk-group-heading=""><div aria-hidden="true" id="' + groupId + '">Cursos recomendados</div><button type="button" data-academy-ask-ai="" aria-label="Ask AI" title="Ask AI" class="outline-none m-0 border-0 bg-transparent cursor-pointer inline-flex size-8 items-center justify-center p-0 text-gray-900 hover:text-gray-1000"><svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true"><path fill="currentColor" d="M8 1.25l1.25 3.5L12.75 6 9.25 7.25 8 10.75 6.75 7.25 3.25 6l3.5-1.25L8 1.25Zm4.25 8.5.7 1.95 1.8.7-1.8.7-.7 1.9-.7-1.9-1.8-.7 1.8-.7.7-1.95Z"/></svg></button></div>' +
        '<div aria-labelledby="' + groupId + '" cmdk-group-items="" role="group"></div>' +
        '</div></div></div></div></div>' +
        (isMobile ? '</div></div>' : '');

      var itemsRoot = dialog.querySelector('[aria-labelledby="' + groupId + '"]');
      var shortQueryRoot = dialog.querySelector("[data-short-query-items]");
      shortQueryRoot.appendChild(createShortQueryItem());
      courses.forEach(function (course, index) {
        itemsRoot.appendChild(createCourseItem(course, index));
      });

      portal.appendChild(overlay);
      portal.appendChild(dialog);
      document.body.appendChild(portal);

      var input = dialog.querySelector("[cmdk-input]");
      var escButton = dialog.querySelector(".style_escButton__v426S");

      overlay.addEventListener("click", function () {
        overlayManager.close("academy", { source: "backdrop", restoreFocus: true });
      });
      escButton.addEventListener("click", function () {
        overlayManager.close("academy", { source: "esc-button", restoreFocus: true });
      });
      var aiButton = dialog.querySelector("[data-academy-ai]");
      if (aiButton) aiButton.addEventListener("click", function () { askAiFromSearch(dialog); });
      input.addEventListener("input", function () {
        var answer = dialog.querySelector("[data-academy-ai-answer]");
        if (answer) answer.hidden = true;
        updateResults(dialog);
      });
      updateResults(dialog);
      dialog.focus();
      input.focus();
      return true;
    }

    overlayManager.register("academy", {
      group: "modal",
      blocksScroll: true,
      dismissOnEscape: true,
      closeGroupsOnOpen: ["header"],
      open: openMenu,
      close: closeMenu,
    });

    document.addEventListener("click", function (event) {
      var launcher = event.target.closest && event.target.closest(launcherSelector);

      if (!launcher) {
        return;
      }

      event.preventDefault();
      overlayManager.open("academy", { source: "launcher", opener: launcher });
    });

    document.addEventListener("keydown", function (event) {
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        overlayManager.open("academy", { source: "keyboard" });
      }
    });
  })();

  """

  # Normalize checkout line endings so the served bytes are always
  # the LF form extracted from the bundle.
  @js String.replace(@raw, "\r\n", "\n")
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  @doc "The generated JavaScript for this script."
  def js, do: @js

  @doc "The generated JavaScript as a base64 data URI, ready to serve."
  def data_uri, do: @data_uri
end
