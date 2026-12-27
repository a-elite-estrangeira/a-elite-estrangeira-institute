defmodule AEliteEstrangeiraWeb.PageReady do
  @moduledoc """
  Page-ready boot signal. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  99-page-ready.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 99-page-ready.js */
  (function () {
    "use strict";
    var finished=false;
    function raf2(){return new Promise(function(resolve){requestAnimationFrame(function(){requestAnimationFrame(resolve);});});}
    function stylesheetReady(link){return new Promise(function(resolve){if(link.sheet)return resolve();link.addEventListener("load",resolve,{once:true});link.addEventListener("error",resolve,{once:true});});}
    async function finish(force){if(finished)return;try{if(!force)await Promise.all(Array.from(document.querySelectorAll('link[rel="stylesheet"]')).map(stylesheetReady));await raf2();}finally{if(finished)return;finished=true;document.documentElement.classList.remove("site-booting");document.documentElement.classList.add("site-ready");document.body&&document.body.removeAttribute("aria-busy");window.dispatchEvent(new Event("site:ready"));}}
    function start(){if(document.body)document.body.setAttribute("aria-busy","true");finish();}
    if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",start,{once:true});else start();
    window.addEventListener("pageshow",function(event){if(event.persisted){document.documentElement.classList.remove("site-booting");document.documentElement.classList.add("site-ready");}});
    setTimeout(function(){if(!finished)finish(true);},1500);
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
