// The preload of the two overlay windows (resources/glow.html, resources/capsule.html):
// state in from the shell, the capsule's answers and its height out, and — on Linux — the
// glow's word that the pointer reached it, which a click-through window never sees (glow.ts).
import { contextBridge, ipcRenderer } from "electron";

type Listener = (state: unknown) => void;

function onState(listener: Listener): () => void {
  const handler = (_e: Electron.IpcRendererEvent, state: unknown) => listener(state);
  ipcRenderer.on("soven:overlay:state", handler);
  ipcRenderer.send("soven:overlay:ready");
  return () => ipcRenderer.off("soven:overlay:state", handler);
}

contextBridge.exposeInMainWorld("sovenGlow", {
  onState,
  platform: process.platform,
  leak: (x: number, y: number, type: string) => ipcRenderer.send("soven:overlay:leak", { x, y, type }),
});
contextBridge.exposeInMainWorld("sovenCapsule", {
  onState,
  act: (card: string, action: string) => ipcRenderer.send("soven:overlay:act", { card, action }),
  resize: (height: number) => ipcRenderer.send("soven:overlay:resize", height),
});
