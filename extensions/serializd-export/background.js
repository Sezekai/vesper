// The toolbar button opens the export panel on Serializd (opening Serializd first if needed).
browser.browserAction.onClicked.addListener(async (tab) => {
  const onSite = /^https?:\/\/(www\.)?serializd\.com\//.test(tab.url || '');
  if (onSite) {
    try {
      await browser.tabs.sendMessage(tab.id, { cmd: 'open' });
      return;
    } catch (e) {
      // The page was open before the extension was added: reload it so the panel can load.
      await browser.tabs.reload(tab.id);
      return;
    }
  }
  await browser.tabs.create({ url: 'https://www.serializd.com/?vesper-export=1' });
});
