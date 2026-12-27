try{
(function () {
  "use strict";
  var finished=false;
  function raf2(){return new Promise(function(resolve){requestAnimationFrame(function(){requestAnimationFrame(resolve);});});}
  function stylesheetReady(link){return new Promise(function(resolve){if(link.sheet)return resolve();link.addEventListener("load",resolve,{once:true});link.addEventListener("error",resolve,{once:true});});}
  async function finish(force){if(finished)return;try{if(!force){var critical=document.querySelector('link[rel="stylesheet"][fetchpriority="high"]')||document.querySelector('link[rel="stylesheet"]');if(critical)await stylesheetReady(critical);}await raf2();}finally{if(finished)return;finished=true;document.documentElement.classList.remove("site-booting");document.documentElement.classList.add("site-ready");document.body&&document.body.removeAttribute("aria-busy");window.dispatchEvent(new Event("site:ready"));}}
  function start(){if(document.body)document.body.setAttribute("aria-busy","true");finish();}
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",start,{once:true});else start();
  window.addEventListener("pageshow",function(event){if(event.persisted){document.documentElement.classList.remove("site-booting");document.documentElement.classList.add("site-ready");}});
  setTimeout(function(){if(!finished)finish(true);},1500);
})();

}catch(e){console.error('elite:PageReady',e)}
});
;
document.addEventListener('DOMContentLoaded',function(){
