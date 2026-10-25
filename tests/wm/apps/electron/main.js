// A frameless Electron window like Discord's: its own title bar with a
// maximize button (top right, 46px wide, 32px tall) that toggles like Discord's.
const { app, BrowserWindow, ipcMain } = require("electron");
const id = process.argv.find((a) => a.startsWith("--wmid="))?.slice(7) || "etest";
app.setName(id);
app.whenReady().then(() => {
  const win = new BrowserWindow({ width: 900, height: 600, frame: false, backgroundColor: "#202024",
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  win.setTitle(id);
  win.loadURL("data:text/html," + encodeURIComponent(`<body style="margin:0;background:#202024;color:#ddd;font:14px sans-serif">
    <div style="height:32px;display:flex;-webkit-app-region:drag;background:#303036">
      <span style="flex:1;padding:8px">${id}</span>
      <div id=max style="width:46px;-webkit-app-region:no-drag;background:#505058;text-align:center;line-height:32px">□</div>
    </div>
    <script>document.getElementById("max").onclick = () => require("electron").ipcRenderer.send("max")</script></body>`));
  ipcMain.on("max", () => (win.isMaximized() ? win.unmaximize() : win.maximize()));
});
