import { invoke } from '@tauri-apps/api/core';
export interface Range { min:number;max:number }
export interface DesktopSettings {linked:boolean;followWindows:boolean;themeCoreEnabled:boolean;ranges:Record<string,Range>}
export interface Monitor {id:string;name:string;brightness:number;internal:boolean;primary:boolean}
export interface DesktopSnapshot {settings:DesktopSettings;monitors:Monitor[];theme:{dark:boolean;wallpaper:string;lightWallpaper:string;darkWallpaper:string;lightTime:string;darkTime:string;lightHotkey:string;darkHotkey:string;scheduled:boolean;coreRunning:boolean};hotkeysReady:boolean;lastError:string|null}
export const getDesktopSnapshot=()=>invoke<DesktopSnapshot>('get_desktop_snapshot');
export const saveDesktopSettings=(settings:DesktopSettings)=>invoke<void>('save_desktop_settings',{settings});
export const setBrightness=(value:number,target?:string)=>invoke<Monitor[]>('set_linked_brightness',{value,target:target??null});
export function logicalBrightness(m:Monitor,s:DesktopSettings):number{const r=s.ranges[m.id]??{min:0,max:100};return Math.round(Math.max(0,Math.min(100,(m.brightness-r.min)*100/(r.max-r.min))))}
