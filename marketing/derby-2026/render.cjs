const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(); const dir='/home/user/chatly/marketing/derby-2026/';
 for (const [w,h,cls,name] of [[1080,1350,'','Soweto_Derby_Final_Feed_1080x1350.png'],[1080,1920,'story','Soweto_Derby_Final_Story_1080x1920.png']]) {
  const p = await b.newPage({viewport:{width:w,height:h}}); await p.goto('file://'+dir+'derby.html');
  if (cls) await p.evaluate(c=>document.documentElement.classList.add(c),cls);
  await p.evaluate(async()=>{await document.fonts.ready;fit();}); await p.waitForTimeout(200); await p.screenshot({path:dir+name}); }
 await b.close(); })();
