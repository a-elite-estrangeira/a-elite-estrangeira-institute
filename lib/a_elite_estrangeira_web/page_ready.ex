defmodule AEliteEstrangeiraWeb.PageReady do

  @raw ~S"""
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

  @js String.replace(@raw, "\r\n", "\n")
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  def js, do: @js

  def data_uri, do: @data_uri
end
