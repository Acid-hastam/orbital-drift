// Ensures even the very first tab opened on cold start uses Space Home
// instead of racing ahead of --load-extension's chrome_url_overrides hook.
const TARGET_TITLE = "Orbital Drift";
const handled = new Set();

function upgradeStartupNewTabs() {
  chrome.tabs.query({}, (tabs) => {
    for (const tab of tabs) {
      if (!tab.id || handled.has(tab.id)) continue;
      const u = tab.pendingUrl || tab.url || "";
      const isDefaultNtp =
        u === "chrome://newtab/" ||
        u === "chrome://new-tab-page/" ||
        u === "chrome://new-tab-page-third-party/";
      if (isDefaultNtp && tab.title !== TARGET_TITLE) {
        handled.add(tab.id);
        chrome.tabs.update(tab.id, { url: "chrome://newtab/" });
      }
    }
  });
}

chrome.runtime.onStartup.addListener(() => {
  setTimeout(upgradeStartupNewTabs, 300);
});
chrome.runtime.onInstalled.addListener(() => {
  setTimeout(upgradeStartupNewTabs, 300);
});
setTimeout(upgradeStartupNewTabs, 350);
