defmodule AEliteEstrangeiraWeb.DocsFundamentals do
  @moduledoc """
  Docs fundamentals. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  14-docs-fundamentals.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 14-docs-fundamentals.js */
  (function () {
    "use strict";

    var fragments = new Map();
    var fragmentNodes = new Map();
    var initialWrapperHtml = "";
    var renderSequence = 0;
    var removeTocListeners = null;
    var routeFiles = {
      "/docs/fundamentals": "fundamentals",
      "/docs/fundamentals/infrastructure": "fundamentals-infrastructure",
      "/docs/fundamentals/builds": "fundamentals-builds",
      "/docs/fundamentals/what-is-compute": "fundamentals-what-is-compute",
    };

    var sidebarTranslations = {
      "/docs/fundamentals": ["Fundamentals", "Mercado Negro"],
      "/docs/fundamentals/infrastructure": [
        "Request Lifecycle",
        "Ciclo de solicitações",
      ],
      "/docs/fundamentals/builds": ["Build System", "Sistema de build"],
      "/docs/fundamentals/what-is-compute": [
        "What is Compute?",
        "O que é computação?",
      ],
    };

    var fundamentalsTranslations = {
      "Start": "Início",
      "Search": "Buscar",
      "Docs": "Documentação",
      "Incremental Migration": "Migração incremental",
      "Production Checklist": "Checklist de produção",
      "Build AI apps": "Criar aplicativos de IA",
      "Agent Resources": "Recursos para agentes",
      "Run agents and backends": "Executar agentes e backends",
      "Functions": "Funções",
      "Fluid Compute": "Computação fluida",
      "Routing Middleware": "Middleware de roteamento",
      "Cron Jobs": "Tarefas agendadas",
      "Queues": "Filas",
      "Workflows": "Fluxos de trabalho",
      "Container Registry": "Registro de contêineres",
      "Ship and scale": "Publicar e escalar",
      "Projects": "Projetos",
      "Builds": "Builds",
      "Deployments": "Implantações",
      "Domains": "Domínios",
      "Routing": "Roteamento",
      "Storage": "Armazenamento",
      "Integrations": "Integrações",
      "Services": "Serviços",
      "Observe and improve": "Observar e aprimorar",
      "Observability": "Observabilidade",
      "Feature Flags": "Sinalizadores de recursos",
      "Rolling Releases": "Lançamentos graduais",
      "Instant Rollback": "Reversão instantânea",
      "Secure and govern": "Proteger e governar",
      "Firewall": "Firewall",
      "Bot Management": "Gerenciamento de bots",
      "Deployment Protection": "Proteção de implantações",
      "Identity & Access": "Identidade e acesso",
      "Networking": "Redes",
      "Security & Compliance": "Segurança e conformidade",
      "Manage": "Gerenciar",
      "Pricing": "Preços",
      "Plans": "Planos",
      "Spend Management": "Gerenciamento de gastos",
      "Limits": "Limites",
      "Notifications": "Notificações",
      "Support Center": "Central de suporte",
      "Reference": "Referência",
      "Project Configuration": "Configuração do projeto",
      "Webhooks": "Webhooks",
      "Checks": "Verificações",
      "Errors": "Erros",
      "Glossary": "Glossário",
      "Overview": "Visão geral",
      "Copy page": "Copiar página",
      "On this page": "Nesta página",
      "Previous": "Anterior",
      "Next": "Próximo",
      "Was this helpful?": "Isto foi útil?",
      "Send": "Enviar",
      "Vercel fundamental concepts": "Conceitos fundamentais da Vercel",
      "The articles below explain core concepts that shape how Vercel works:":
        "Os artigos abaixo explicam os conceitos centrais que definem como a Vercel funciona:",
      "Learn how requests flow through Vercel's global network, from user to response. Covers global load balancing, security layers, caching, and compute.":
        "Entenda como as solicitações percorrem a rede global da Vercel, do usuário até a resposta. Abrange balanceamento global de carga, camadas de segurança, cache e computação.",
      "Learn how Vercel transforms your source code into optimized assets. Covers framework detection, build environments, and caching.":
        "Entenda como a Vercel transforma seu código-fonte em recursos otimizados. Abrange detecção de framework, ambientes de build e cache.",
      "Understand how Vercel manages building, rendering, and on-demand tasks. Covers servers, serverless, and Fluid compute.":
        "Entenda como a Vercel gerencia build, renderização e tarefas sob demanda. Abrange servidores, serverless e Computação Fluida.",
      "How Vercel builds your application": "Como a Vercel realiza o build da sua aplicação",
      "This guide explains what happens during that transformation, from the moment Vercel receives your code to when your application is ready to handle its first request.":
        "Este guia explica o que acontece durante essa transformação, desde o momento em que a Vercel recebe seu código até a aplicação estar pronta para atender à primeira solicitação.",
      "When you push code to Vercel, your source files need to be transformed into something that can actually run on the internet. This transformation is what we call the build process. It takes your React components, your API routes, your configuration files, and turns them into optimized HTML, JavaScript bundles, and server-side functions that Vercel's infrastructure can serve to users around the world.":
        "Quando você envia código para a Vercel, os arquivos-fonte precisam ser transformados em algo que possa executar na internet. Essa transformação é o processo de build: componentes React, rotas de API e arquivos de configuração tornam-se HTML otimizado, pacotes JavaScript e funções do lado do servidor distribuídas pela infraestrutura da Vercel.",
      "Starting a build": "Iniciando um build",
      "A build begins when Vercel receives new code to deploy. This can happen when:":
        "Um build começa quando a Vercel recebe novo código para implantação. Isso acontece quando:",
      "you push a commit to a": "você envia um commit para um",
      "connected Git repository": "repositório Git conectado",
      "you trigger a build through the": "você inicia um build pela",
      "you deploy from the dashboard": "você realiza a implantação pelo painel",
      "you deploy from the": "você realiza a implantação pela",
      "When a build request arrives, Vercel first validates the request and checks your":
        "Quando uma solicitação de build chega, a Vercel primeiro valida a solicitação e verifica a",
      "Providing there is availability": "Havendo disponibilidade",
      ", the build will start.": ", o build será iniciado.",
      "The build environment": "O ambiente de build",
      "Each build runs in its own isolated virtual machine. Vercel provisions this environment on-demand, ensuring your build has dedicated resources and can't be affected by other builds running on the platform. The environment comes pre-configured with common":
        "Cada build é executado em sua própria máquina virtual isolada. A Vercel provisiona esse ambiente sob demanda, garantindo recursos dedicados e evitando interferência de outros builds. O ambiente vem pré-configurado com",
      "build tools and runtimes": "ferramentas de build e runtimes comuns",
      ", including Node.js, Python, Ruby, and Go, so most projects can build without any special setup.":
        ", incluindo Node.js, Python, Ruby e Go, permitindo que a maioria dos projetos seja compilada sem configuração especial.",
      "The isolation also provides security. Your source code, environment variables, and build artifacts remain private to your build. Once the build completes, the environment is destroyed.":
        "O isolamento também oferece segurança. Código-fonte, variáveis de ambiente e artefatos permanecem privados durante o build. Ao final, o ambiente é destruído.",
      "Understanding your project": "Entendendo seu projeto",
      "Before running any commands, Vercel inspects your project to understand what it's working with. This inspection looks at your package files, configuration, and directory structure to detect which":
        "Antes de executar comandos, a Vercel inspeciona os arquivos de pacotes, a configuração e a estrutura de diretórios do projeto para detectar qual",
      "you're using.": "está sendo utilizado.",
      "Framework detection matters because different frameworks have different build requirements. For example, a Next.js application needs":
        "A detecção do framework é importante porque cada tecnologia possui requisitos de build diferentes. Por exemplo, uma aplicação Next.js precisa de",
      ", but a plain static site might not need a build command at all. By detecting your framework automatically, Vercel can apply sensible defaults without requiring you to configure anything.":
        ", enquanto um site estático simples talvez não precise de comando de build. Ao detectar automaticamente o framework, a Vercel aplica padrões adequados sem exigir configuração manual.",
      "When Vercel recognizes your framework, it applies a preset that configures the":
        "Quando a Vercel reconhece o framework, aplica uma predefinição que configura o",
      "install command": "comando de instalação",
      "build command": "comando de build",
      "output directory": "diretório de saída",
      ". You can override any of these settings if your project has specific requirements, but most projects work with the defaults.":
        ". Você pode substituir essas configurações quando o projeto tiver requisitos específicos, mas a maioria funciona com os padrões.",
      "Installing dependencies": "Instalando dependências",
      "With the environment ready and your project understood, Vercel begins the":
        "Com o ambiente pronto e o projeto identificado, a Vercel inicia a",
      "build step": "etapa de build",
      "by installing dependencies. It detects your": "instalando dependências. Ela detecta o",
      "package manager": "gerenciador de pacotes",
      "by looking for lockfiles. For example, if it finds": "pelos arquivos de lock. Por exemplo, se encontrar",
      ", it uses pnpm. This detection ensures your dependencies install exactly as they do on your local machine, using the same package manager and respecting the same lockfile.":
        ", utiliza pnpm. Essa detecção garante que as dependências sejam instaladas como na máquina local, com o mesmo gerenciador e arquivo de lock.",
      "these installed dependencies between builds. When you push your next commit, the cache is restored before installation begins. If your lockfile hasn't changed, installation can complete in seconds rather than minutes. This caching is automatic and requires no configuration.":
        "as dependências instaladas entre builds. No próximo commit, o cache é restaurado antes da instalação. Se o arquivo de lock não mudou, a instalação termina em segundos. Esse cache é automático e não exige configuração.",
      "Running the build": "Executando o build",
      "Once dependencies are installed, Vercel runs your build command. This is where the real transformation of files into build assets happens.":
        "Após instalar as dependências, a Vercel executa o comando de build. É nessa etapa que os arquivos são transformados em artefatos de implantação.",
      "What occurs during this phase depends entirely on your framework. For a Next.js application, the build command compiles React components, pre-renders static pages, analyzes which routes need server-side rendering, and bundles everything for production. For a simpler static site generator, the build might just process markdown files into HTML.":
        "O que acontece nessa fase depende do framework. Em uma aplicação Next.js, o build compila componentes React, pré-renderiza páginas estáticas, identifica rotas com renderização no servidor e empacota tudo para produção. Em um gerador de sites estáticos, pode apenas converter Markdown em HTML.",
      "During the build, your framework has access to": "Durante o build, o framework acessa as",
      "you've configured in your project settings. This allows the build to include API keys, feature flags, or other configuration that differs between environments. Preview deployments can use different variables than production, enabling you to test against staging backends before going live.":
        "configuradas no projeto. Isso permite incluir chaves de API, sinalizadores de recursos e configurações diferentes por ambiente. Implantações de pré-visualização podem usar variáveis distintas da produção para testar backends de homologação.",
      "The build runs until completion or until it hits the": "O build é executado até terminar ou atingir o",
      ". If you want your build to run faster, you may need to optimize your build process or upgrade to a":
        ". Para acelerar o build, talvez seja necessário otimizar o processo ou utilizar uma",
      "build machine with more resources": "máquina de build com mais recursos",
      "Producing output": "Produzindo a saída",
      "As your build command runs, it produces output files. These might be HTML pages, JavaScript bundles, CSS files, images, or compiled server-side code. Vercel needs to understand what each of these files is and how to serve them.":
        "Durante a execução, o build produz páginas HTML, pacotes JavaScript, arquivos CSS, imagens ou código compilado do servidor. A Vercel precisa identificar cada arquivo e como entregá-lo.",
      "comes in. It's a standardized format that describes everything Vercel needs to know about your built application. Your framework produces this output automatically. It specifies which files are static assets that can be cached globally, which files are":
        "é utilizada. Trata-se de um formato padronizado que descreve a aplicação compilada, indicando quais arquivos são recursos estáticos com cache global e quais são",
      "that need to run on servers, and how requests should be routed between them.":
        "que precisam executar em servidores, além de definir como as solicitações serão roteadas.",
      "The routing configuration is particularly important. It captures the":
        "A configuração de roteamento é especialmente importante. Ela reúne",
      "from your framework configuration or": "da configuração do framework ou do arquivo",
      "file. This information becomes the metadata that Vercel's proxy uses to route incoming requests to the right resources.":
        ". Essas informações se tornam os metadados usados pelo proxy da Vercel para encaminhar solicitações aos recursos corretos.",
      "Finalizing the deployment": "Finalizando a implantação",
      "Once the build produces its output, Vercel uploads everything to the appropriate storage. Static assets go to globally distributed storage where they can be served from":
        "Quando o build produz a saída, a Vercel envia tudo ao armazenamento apropriado. Recursos estáticos seguem para armazenamento global distribuído e são entregues por",
      "locations close to your users. Vercel Functions are deployed to":
        "próximas aos usuários. As Funções da Vercel são implantadas em",
      "where they can handle dynamic requests.": "onde atendem solicitações dinâmicas.",
      "The routing metadata propagates across Vercel's network, ensuring every point of presence knows how to handle requests for your new deployment. Finally, Vercel assigns a unique URL to the":
        "Os metadados de roteamento se propagam pela rede da Vercel, garantindo que cada ponto de presença saiba tratar as solicitações da nova implantação. Por fim, a Vercel atribui uma URL exclusiva à",
      "and, if this is a production deployment, updates your":
        "e, se for uma implantação de produção, atualiza o",
      "to point to the new build.": "para apontar para o novo build.",
      "Your application is now live. When users visit your site, their requests flow through the infrastructure described in":
        "Sua aplicação está online. Quando os usuários acessam o site, as solicitações percorrem a infraestrutura descrita em",
      ", hitting the cache for static content and invoking your functions for dynamic responses.":
        ", consultando o cache para conteúdo estático e acionando funções para respostas dinâmicas.",
      "Configure a Build": "Configurar um build",
      "Customize build commands, output directories, environment variables, and build machine resources.":
        "Personalize comandos de build, diretórios de saída, variáveis de ambiente e recursos da máquina de build.",
      "Learn about the specification that enables any framework to deploy to Vercel.":
        "Conheça a especificação que permite a qualquer framework implantar na Vercel.",
      "How requests flow through Vercel": "Como as solicitações percorrem a Vercel",
      "What is Compute?": "O que é computação?",
      "Where does compute happen?": "Onde ocorre a computação?",
      "Compute in practice": "Computação na prática",
      "Servers": "Servidores",
      "Server advantages": "Vantagens dos servidores",
      "Server disadvantages": "Desvantagens dos servidores",
      "Serverless advantages": "Vantagens do serverless",
      "Serverless disadvantages": "Desvantagens do serverless",
      "Cold starts": "Inicializações a frio",
      "Region model": "Modelo de regiões",
      "High maximum duration": "Duração máxima elevada",
      "Fluid compute": "Computação fluida",
      "How does Fluid compute work": "Como funciona a Computação Fluida",
      "Benefits of Fluid compute": "Benefícios da Computação Fluida",
      "Optimized concurrency": "Concorrência otimizada",
      "Reduction in cold starts": "Redução de inicializações a frio",
      "Dynamic scaling": "Escalonamento dinâmico",
      "Background processing": "Processamento em segundo plano",
      "Cross-region failover": "Failover entre regiões",
      "Compute instance sharing": "Compartilhamento de instâncias de computação",
      "Enabling Fluid compute": "Ativando a Computação Fluida",
      "Last updated": "Última atualização",
      "June 17, 2026": "17 de junho de 2026",
      "March 19, 2026": "19 de março de 2026",
      "Request Lifecycle": "Ciclo de solicitações",
      "Build System": "Sistema de build",
      "Getting started": "Primeiros passos"
    };

    function normalizedPathname(url) {
      var pathname = url.pathname.replace(/\/+$/, "");
      return pathname || "/";
    }

    function routeKey(url) {
      var pathname = normalizedPathname(url);
      if (pathname === "/" || pathname === "/docs") return "docs-home";
      return routeFiles[pathname] || "";
    }

    function supportedUrl(url) {
      return url.origin === location.origin && Boolean(routeKey(url));
    }

    function getWrapper() {
      return document.querySelector(
        "main.layout-module__FPY_ma__main > .layout-module__FPY_ma__wrapper"
      );
    }

    function parseFragment(html) {
      var template = document.createElement("template");
      template.innerHTML = html.trim();
      return template.content.firstElementChild;
    }

    function cachedFragment(key, html) {
      var node = fragmentNodes.get(key);
      if (!node) {
        node = parseFragment(html);
        if (node) fragmentNodes.set(key, node);
      }
      return node ? node.cloneNode(true) : null;
    }

    function replaceExactText(root, original, translated) {
      var candidates;

      if (!root) return;

      candidates = [root].concat(Array.from(root.querySelectorAll("*")));
      candidates.forEach(function (element) {
        if (
          element.children.length === 0 &&
          (element.textContent || "").trim() === original
        ) {
          element.textContent = translated;
        }
      });
    }

    function localizeControls(root) {
      Object.keys(sidebarTranslations).forEach(function (href) {
        var translation = sidebarTranslations[href];
        replaceExactText(root, translation[0], translation[1]);
      });

      replaceExactText(root, "Search Docs", "Buscar documentação");
      replaceExactText(root, "Overview", "Visão geral");
      replaceExactText(root, "Copy page", "Copiar página");
      replaceExactText(root, "On this page", "Nesta página");
      replaceExactText(root, "Previous", "Anterior");
      replaceExactText(root, "Next", "Próximo");
      replaceExactText(root, "Was this helpful?", "Isto foi útil?");
      replaceExactText(root, "Send", "Enviar");

      Object.keys(fundamentalsTranslations).forEach(function (original) {
        replaceExactText(root, original, fundamentalsTranslations[original]);
      });

      Array.from(root.querySelectorAll('button[aria-label="Search Docs"]')).forEach(
        function (button) {
          button.setAttribute("aria-label", "Buscar documentação");
        }
      );

      Array.from(root.querySelectorAll("textarea")).forEach(function (textarea) {
        if (textarea.placeholder === "Your feedback...") {
          textarea.placeholder = "Seu feedback...";
        }
      });
    }

    function setTocItemActive(item, active) {
      item.setAttribute("data-docs-toc-item", "");
      item.setAttribute("data-docs-toc-active", active ? "true" : "false");

      if (active) {
        item.classList.remove("text-gray-900");
        item.classList.add("text-gray-1000", "font-medium");
      } else {
        item.classList.remove("text-gray-1000", "font-medium");
        item.classList.add("text-gray-900");
      }
    }

    function setupTableOfContents(root) {
      var aside = root.querySelector('aside[aria-labelledby="toc-heading"]');
      var list;
      var items;
      var frame = 0;

      if (typeof removeTocListeners === "function") {
        removeTocListeners();
        removeTocListeners = null;
      }

      if (!aside) return;

      list = aside.querySelector("ul");
      items = Array.from(list ? list.children : []).filter(function (item) {
        return item.querySelector('a[href^="#"]');
      });

      if (!items.length) return;

      function targetFor(item) {
        var link = item.querySelector('a[href^="#"]');
        var hash = link && link.getAttribute("href").slice(1);
        try {
          return hash ? document.getElementById(decodeURIComponent(hash)) : null;
        } catch (_error) {
          return hash ? document.getElementById(hash) : null;
        }
      }

      function activate(nextItem) {
        items.forEach(function (item) {
          setTocItemActive(item, item === nextItem);
        });

        if (nextItem && list) {
          var itemTop = nextItem.offsetTop;
          var itemBottom = itemTop + nextItem.offsetHeight;
          if (itemTop < list.scrollTop) {
            list.scrollTo({ top: itemTop, behavior: "smooth" });
          } else if (itemBottom > list.scrollTop + list.clientHeight) {
            list.scrollTo({
              top: itemBottom - list.clientHeight,
              behavior: "smooth",
            });
          }
        }
      }

      function updateActiveItem() {
        var threshold = 168;
        var active = items[0];

        frame = 0;
        items.forEach(function (item) {
          var target = targetFor(item);
          if (target && target.getBoundingClientRect().top <= threshold) {
            active = item;
          }
        });

        if (
          window.scrollY + window.innerHeight >=
          document.documentElement.scrollHeight - 4
        ) {
          active = items[items.length - 1];
        }

        activate(active);
      }

      function scheduleUpdate() {
        if (frame) return;
        frame = window.requestAnimationFrame(updateActiveItem);
      }

      items.forEach(function (item) {
        var link = item.querySelector('a[href^="#"]');
        link.addEventListener("click", function (event) {
          var target = targetFor(item);
          if (!target) return;

          event.preventDefault();
          history.replaceState(history.state, "", link.getAttribute("href"));
          target.scrollIntoView({ behavior: "smooth", block: "start" });
          activate(item);
        });
      });

      window.addEventListener("scroll", scheduleUpdate, { passive: true });
      window.addEventListener("resize", scheduleUpdate);
      updateActiveItem();

      removeTocListeners = function () {
        window.removeEventListener("scroll", scheduleUpdate);
        window.removeEventListener("resize", scheduleUpdate);
        if (frame) {
          window.cancelAnimationFrame(frame);
        }
      };
    }

    function setupFeedback(root) {
      Array.from(root.querySelectorAll("[data-feedback-inline]")).forEach(
        function (feedback) {
          var card = feedback.firstElementChild;
          var buttons = Array.from(
            feedback.querySelectorAll('button[role="radio"]')
          );
          var form = feedback.querySelector("form");
          var textarea = form && form.querySelector("textarea");
          var submitButton = form && form.querySelector('button[type="submit"]');
          var selectedRating = 0;

          if (!card || !buttons.length || feedback.dataset.docsReady) return;

          feedback.dataset.docsReady = "true";
          card.classList.add("docs-feedback-card");
          feedback.setAttribute("aria-live", "polite");

          function syncFeedbackCardSize() {
            if (card.classList.contains("is-open")) {
              card.style.width = "336px";
              card.style.height = card.classList.contains("has-error")
                ? "271px"
                : "243px";
              card.style.borderRadius = "12px";
            }
          }

          function clearError() {
            var error = form && form.querySelector("[data-docs-feedback-error]");
            if (error) error.remove();
            card.classList.remove("has-error");
            if (textarea) {
              textarea.removeAttribute("aria-invalid");
              textarea.removeAttribute("aria-describedby");
            }
          }

          function showError(message) {
            if (!form) return;
            var error = form.querySelector("[data-docs-feedback-error]");
            var errorId;
            var fieldGroup;
            if (!error) {
              error = document.createElement("div");
              error.setAttribute("data-docs-feedback-error", "");
              error.className = "docs-feedback-error";
              errorId = (textarea && textarea.id ? textarea.id : "docs-feedback") + "-error";
              error.id = errorId;
              fieldGroup = textarea && textarea.closest("label") && textarea.closest("label").parentElement;
              if (fieldGroup) {
                fieldGroup.insertBefore(error, textarea.closest("label").nextElementSibling);
              } else {
                form.prepend(error);
              }
            }
            error.textContent = String(message || "Não foi possível enviar o feedback.");
            if (textarea) {
              textarea.setAttribute("aria-invalid", "true");
              textarea.setAttribute("aria-describedby", error.id);
            }
            card.classList.add("has-error", "is-open");
            syncFeedbackCardSize();
          }

          buttons.forEach(function (button, index) {
            button.addEventListener("click", function () {
              selectedRating = index + 1;
              buttons.forEach(function (candidate) {
                candidate.setAttribute(
                  "aria-checked",
                  candidate === button ? "true" : "false"
                );
              });
              clearError();
              card.classList.add("is-open");
              syncFeedbackCardSize();
              if (textarea) window.setTimeout(function () { textarea.focus({ preventScroll: true }); }, 120);
            });
          });

          if (form) {
            form.addEventListener("submit", async function (event) {
              event.preventDefault();
              if (!selectedRating) {
                showError("Selecione uma avaliação antes de enviar.");
                return;
              }

              clearError();
              if (submitButton) {
                submitButton.disabled = true;
                submitButton.setAttribute("aria-busy", "true");
              }

              try {
                var response = await fetch("/api/docs/feedback", {
                  method: "POST",
                  cache: "no-store",
                  headers: { "content-type": "application/json" },
                  body: JSON.stringify({
                    rating: selectedRating,
                    comment: textarea ? textarea.value.trim() : "",
                    pathname: location.pathname,
                    pageTitle: document.querySelector("main h1")?.textContent?.trim() || document.title || "",
                  }),
                });
                var payload = await response.json().catch(function () { return {}; });
                if (!response.ok) throw new Error(payload.error || "Não foi possível registrar o feedback.");

                // O feedback é persistido silenciosamente. Mantemos o mesmo widget
                // em vez de criar uma confirmação/modal que não existe na referência.
                card.classList.remove("is-open", "has-error", "is-submitted");
                card.style.width = "274px";
                card.style.height = "48px";
                card.style.borderRadius = "30px";
                if (textarea) textarea.value = "";
              } catch (error) {
                showError(error && error.message ? error.message : "Não foi possível enviar o feedback.");
                if (textarea) textarea.focus({ preventScroll: true });
              } finally {
                if (submitButton && submitButton.isConnected) {
                  submitButton.disabled = false;
                  submitButton.removeAttribute("aria-busy");
                }
              }
            });
          }
        }
      );
    }



    function setSidebarCurrentItem(root, url) {
      var pathname = normalizedPathname(url || new URL(location.href));
      var header = root.querySelector(
        '[data-testid="docs-sidebar/section-header"]'
      );
      var list = header && header.nextElementSibling;
      var links = Array.from(list ? list.querySelectorAll("a[href]") : []);

      links.forEach(function (link) {
        var linkPathname = normalizedPathname(new URL(link.href, location.href));
        var isCurrent = linkPathname === pathname;

        link.setAttribute("aria-current", isCurrent ? "page" : "false");
        link.classList.toggle("bg-gray-200", isCurrent);
        link.classList.toggle("active:bg-gray-300", isCurrent);
        link.classList.toggle("hover:bg-gray-100", !isCurrent);
        link.classList.toggle("focus-visible:bg-gray-100", !isCurrent);
      });
    }

    function refreshVisibleSidebarHighlights(panel) {
      window.setTimeout(function () {
        Array.from(
          panel.querySelectorAll("[data-context-sliding-highlight]")
        ).forEach(function (group) {
          if (typeof group._contextHighlightRefresh === "function") {
            group._contextHighlightRefresh();
          }
        });
      }, 220);
    }

    function setupSidebarSectionBack(root) {
      var header = root.querySelector(
        '[data-testid="docs-sidebar/section-header"]'
      );
      var button = header && header.querySelector("button");
      var detailPanel = header && header.parentElement;
      var mainPanel = detailPanel && detailPanel.previousElementSibling;
      var hiddenClasses = [
        "pointer-events-none",
        "absolute",
        "inset-x-0",
        "top-0",
        "translate-x-2",
        "opacity-0",
        "blur-[2px]",
        "motion-reduce:invisible",
      ];

      if (!button || !detailPanel || !mainPanel) return;

      button.setAttribute(
        "aria-label",
        "Voltar para todas as seções da documentação"
      );

      button.addEventListener("click", function () {
        mainPanel.className = "";
        mainPanel.removeAttribute("inert");

        detailPanel.className = hiddenClasses.join(" ");
        detailPanel.setAttribute("inert", "");

        refreshVisibleSidebarHighlights(mainPanel);
      });
    }

    function setupFragment(root, url) {
      localizeControls(root);
      setSidebarCurrentItem(root, url);
      setupSidebarSectionBack(root);
      setupTableOfContents(root);
      setupFeedback(root);

      window.requestAnimationFrame(function () {
        if (typeof window.initContextSlidingDocsSidebar === "function") {
          window.initContextSlidingDocsSidebar();
        }
      });
    }

    function setupExternallyUpdatedContent(event) {
      var root;
      var source = event && event.detail && event.detail.source;

      if (source && !["static-html", "revo-spa", "revo-spa-restore"].includes(source)) {
        return;
      }

      root = getWrapper();
      if (!root) return;

      setupTableOfContents(root);
      setupFeedback(root);
    }

    async function fragmentHtml(key) {
      var response;
      var html;

      if (fragments.has(key)) return fragments.get(key);

      response = await fetch(
        "/src/docs-content/" + encodeURIComponent(key) + ".html",
        { cache: "force-cache" }
      );

      if (!response.ok) {
        throw new Error(
          "Conteúdo de documentação indisponível para " +
            key +
            " (" +
            response.status +
            ")."
        );
      }

      html = await response.text();
      fragments.set(key, html);
      return html;
    }

    async function render(url) {
      var key = routeKey(url);
      var sequence = ++renderSequence;
      var current = getWrapper();
      var replacement;
      var html;

      if (!key || !current) return;

      current.setAttribute("aria-busy", "true");

      try {
        if (key === "docs-home") {
          replacement = cachedFragment("docs-home", initialWrapperHtml);
        } else {
          html = await fragmentHtml(key);
          if (sequence !== renderSequence) return;
          replacement = cachedFragment(key, html);
        }

        if (!replacement) {
          throw new Error("Fragmento de documentação inválido para " + key + ".");
        }

        replacement.removeAttribute("aria-busy");
        replacement.classList.add("docs-fragment-enter");
        current.replaceWith(replacement);
        setupFragment(replacement, url);
        document.body.setAttribute("data-docs-route", key);
        document.title =
          key === "docs-home"
            ? "ILLUMINATI DARK WEB MONITORING | A Elite Estrangeira"
            : "Mercado Negro | ILLUMINATI DARK WEB MONITORING";
        window.scrollTo({ top: 0, behavior: "instant" });

        document.dispatchEvent(
          new CustomEvent("docs:content-updated", {
            detail: { key: key },
          })
        );
      } catch (error) {
        current.removeAttribute("aria-busy");
        console.error(error);
      }
    }

    function initDocsFundamentals() {
      var wrapper;
      var currentPath;

      if (!document.body || document.body.dataset.page !== "docs") return;

      wrapper = getWrapper();
      if (!wrapper) return;

      currentPath = normalizedPathname(new URL(location.href));

      document.addEventListener(
        "docs:content-updated",
        setupExternallyUpdatedContent
      );

      // Frameworks usa páginas HTML estáticas montadas a partir dos arquivos
      // fornecidos. Nesta rota o JavaScript só conecta comportamentos existentes;
      // não cria nem substitui o conteúdo/markup da página.
      if (currentPath === "/docs/frameworks" || currentPath === "/docs/frameworks/full-stack") {
        setupSidebarSectionBack(wrapper);
        setupTableOfContents(wrapper);
        window.requestAnimationFrame(function () {
          if (typeof window.initContextSlidingDocsSidebar === "function") {
            window.initContextSlidingDocsSidebar();
          }
        });
        return;
      }

      initialWrapperHtml = wrapper.outerHTML;
      setupFragment(wrapper, new URL(location.href));

      document.addEventListener("click", function (event) {
        var link = event.target.closest("a[href]");
        var url;

        if (
          !link ||
          event.defaultPrevented ||
          (typeof event.button === "number" && event.button !== 0) ||
          event.metaKey ||
          event.ctrlKey ||
          event.shiftKey ||
          event.altKey ||
          link.target
        ) {
          return;
        }

        if (link.hasAttribute("data-system-utility")) {
          return;
        }

        url = new URL(link.href, location.href);
        if (!supportedUrl(url) || url.hash) return;

        event.preventDefault();
        history.pushState({ docsRoute: routeKey(url) }, "", url);
        render(url);
      });

      window.addEventListener("popstate", function () {
        render(new URL(location.href));
      });

      document.addEventListener("pointerover", function (event) {
        var link = event.target.closest && event.target.closest("a[href]");
        var url;
        var key;
        if (!link) return;
        url = new URL(link.href, location.href);
        if (!supportedUrl(url)) return;
        key = routeKey(url);
        if (key && key !== "docs-home") fragmentHtml(key).catch(function () {});
      }, { passive: true });

      if (!["/", "/docs"].includes(normalizedPathname(new URL(location.href)))) {
        render(new URL(location.href));
      }
    }

    function startAfterDocsChromeReady() {
      function run() {
        if (
          document.body &&
          document.body.dataset.page === "docs" &&
          document.body.hasAttribute("data-docs-chrome-loading")
        ) {
          window.addEventListener("docs:sidebar-ready", initDocsFundamentals, { once: true });
          return;
        }
        initDocsFundamentals();
      }

      if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", run, { once: true });
      } else {
        run();
      }
    }

    startAfterDocsChromeReady();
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
