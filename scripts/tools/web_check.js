const fs = require('fs');
async function main() {
  let puppeteer;
  try { puppeteer = require('puppeteer-core'); } catch (e) { console.log('no puppeteer-core'); return; }
  const browser = await puppeteer.launch({
    executablePath: 'google-chrome', headless: 'new',
    args: ['--no-sandbox','--disable-gpu','--enable-unsafe-swiftshader']
  });
  const page = await browser.newPage();
  const logs = [];
  page.on('console', m => logs.push([m.type(), m.text()]));
  page.on('pageerror', e => logs.push(['pageerror', e.message]));
  await page.setViewport({width:960, height:700});
  await page.goto('http://127.0.0.1:8765/', {waitUntil:'networkidle0', timeout:60000});
  await new Promise(r => setTimeout(r, 10000));
  await page.screenshot({path:'/workspace/tower-climb-godot-preview/web_runtime.png'});
  const blocking = logs.filter(l => l[0]==='pageerror' || l[0]==='error');
  console.log('console_total', logs.length);
  console.log('blocking', JSON.stringify(blocking.slice(0,20)));
  console.log('sample', JSON.stringify(logs.slice(0,40)));
  await browser.close();
}
main().catch(e => { console.error(e); process.exit(0); });
