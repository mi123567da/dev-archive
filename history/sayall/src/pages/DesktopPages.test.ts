// @vitest-environment jsdom
import {mount,flushPromises} from '@vue/test-utils';import {beforeEach,describe,it,expect,vi} from 'vitest';import DisplayPage from './DisplayPage.vue';import AppearancePage from './AppearancePage.vue';
const {invoke,snapshot}=vi.hoisted(()=>({invoke:vi.fn(),snapshot:()=>({settings:{linked:true,followWindows:true,themeCoreEnabled:true,ranges:{}},monitors:[{id:'internal',name:'笔记本内屏',brightness:40,internal:true,primary:false},{id:'external',name:'主屏 · 外接显示器',brightness:50,internal:false,primary:true}],theme:{dark:false,wallpaper:'light.jpg',lightWallpaper:'light.jpg',darkWallpaper:'dark.jpg',lightTime:'07:00',darkTime:'19:00',lightHotkey:'Alt + Q',darkHotkey:'Alt + W',scheduled:true,paused:false,mixed:false,available:[true,true],shortcuts:true,lastError:null,canRestore:false},hotkeysReady:true,lastError:null})}));
vi.mock('@tauri-apps/api/core',()=>({invoke}));
beforeEach(()=>{invoke.mockReset();invoke.mockImplementation(async(name:string)=>name==='get_desktop_snapshot'?snapshot():name==='set_linked_brightness'?snapshot().monitors:snapshot().theme)});
describe('integrated desktop pages',()=>{
 it('retains Windows slider following and saves the switch',async()=>{const w=mount(DisplayPage);await flushPromises();expect(w.text()).toContain('亮度与双屏同步');await w.get('#follow-windows').setValue(false);await flushPromises();expect(invoke).toHaveBeenCalledWith('save_desktop_settings',{settings:expect.objectContaining({followWindows:false})})});
 it('sends linked brightness to both monitors',async()=>{const w=mount(DisplayPage);await flushPromises();await w.get('#linked-brightness').setValue('45');await flushPromises();expect(invoke).toHaveBeenCalledWith('set_linked_brightness',{value:45,target:null})});
 it('changes only the selected monitor while unlinked',async()=>{const w=mount(DisplayPage);await flushPromises();await w.get('#link-screens').setValue(false);await flushPromises();await w.get('#screen-brightness-1').setValue('35');await flushPromises();expect(invoke).toHaveBeenCalledWith('set_linked_brightness',{value:35,target:'external'})});
 it('keeps both original wallpaper paths and hotkey labels',async()=>{const w=mount(AppearancePage);await flushPromises();expect(w.text()).toContain('Alt + Q');expect(w.text()).toContain('Alt + W');expect((w.get('[aria-label="浅色壁纸路径"]').element as HTMLInputElement).value).toBe('light.jpg');expect((w.get('[aria-label="深色壁纸路径"]').element as HTMLInputElement).value).toBe('dark.jpg')});
 it('saves the existing schedule with the documented command',async()=>{const w=mount(AppearancePage);await flushPromises();const button=w.findAll('button').find(b=>b.text()==='保存切换时间')!;await button.trigger('click');await flushPromises();expect(invoke).toHaveBeenCalledWith('save_theme_schedule',{light:'07:00',dark:'19:00',enabled:true})});
 it('uses the matching wallpaper backend command',async()=>{const w=mount(AppearancePage);await flushPromises();await w.findAll('button').find(b=>b.text()==='保存壁纸对应关系')!.trigger('click');await flushPromises();expect(invoke).toHaveBeenCalledWith('set_wallpaper_paths',{light:'light.jpg',dark:'dark.jpg'})});
 it('reports a brightness failure without pretending the level changed',async()=>{invoke.mockImplementation(async(name:string)=>{if(name==='get_desktop_snapshot')return snapshot();throw new Error('屏幕不可用')});const w=mount(DisplayPage);await flushPromises();await w.get('#linked-brightness').setValue('45');await flushPromises();expect(w.get('[role="alert"]').text()).toContain('屏幕不可用')});
 it('uses configured dark and light wallpapers even when brightness is unavailable',async()=>{
   const theme=snapshot().theme;
   invoke.mockImplementation(async(name:string,args?:{dark:boolean})=>{
     if(name==='get_desktop_snapshot') throw new Error('brightness failed');
     if(name==='set_dark_mode') theme.dark=!!args?.dark;
     return {...theme};
   });
   const w=mount(AppearancePage);await flushPromises();
   expect(w.text()).not.toContain('纯黑');
   expect(w.get('#dark-desktop').text()).toContain('深色壁纸');
   for (const dark of [true,true,false]) {
     const target=w.get(dark ? '#dark-desktop' : '#day-desktop');
     await target.trigger('click');await flushPromises();
     expect(invoke).toHaveBeenLastCalledWith('set_dark_mode',{dark});
     expect(target.attributes('aria-pressed')).toBe('true');
     expect(w.find('#restore-desktop').exists()).toBe(false);
   }
   expect(invoke).not.toHaveBeenCalledWith('get_desktop_snapshot');
   w.unmount();
 });
 it('only offers recovery for an unfinished transaction',async()=>{
   let failed=false;
   invoke.mockImplementation(async(name:string)=>{
     if(name==='set_dark_mode'){failed=true;throw new Error('自动恢复未完成')}
     if(name==='restore_desktop')failed=false;
     return {...snapshot().theme,canRestore:failed};
   });
   const w=mount(AppearancePage);await flushPromises();
   await w.get('#dark-desktop').trigger('click');await flushPromises();
   expect(w.get('[role="alert"]').text()).toContain('自动恢复未完成');
   expect(w.get('#restore-desktop').text()).toContain('恢复原桌面');
   expect(w.get('#day-desktop').attributes('disabled')).toBeDefined();
   expect(w.get('#dark-desktop').attributes('disabled')).toBeDefined();
   await w.get('#restore-desktop').trigger('click');await flushPromises();
   expect(invoke).toHaveBeenLastCalledWith('restore_desktop',undefined);
   expect(w.get('#dark-desktop').attributes('disabled')).toBeUndefined();
   expect(w.text()).toContain('原桌面已恢复');
   w.unmount();
 });
 it('shows shortcut conflicts and respects opt-out',async()=>{
   invoke.mockResolvedValue({...snapshot().theme,available:[true,false]});
   const w=mount(AppearancePage);await flushPromises();
   expect(w.text()).toContain('Alt + W · 已占用');
   await w.get('[aria-label="启用主题快捷键"]').setValue(false);await flushPromises();
   expect(invoke).toHaveBeenCalledWith('set_theme_shortcuts',{enabled:false});
   w.unmount();
 });
 it('disables shared slider while unlinked',async()=>{
   const w=mount(DisplayPage);await flushPromises();
   await w.get('#link-screens').setValue(false);await flushPromises();
   expect(w.get('#linked-brightness').attributes('disabled')).toBeDefined();
   w.unmount();
 });
 it('labels Alt W and Alt Q on the correct commands',async()=>{
   const w=mount(AppearancePage);await flushPromises();
   expect(w.get('#dark-desktop').text()).toContain('Alt + W');
   expect(w.get('#day-desktop').text()).toContain('Alt + Q');
   expect(w.get('#dark-desktop').attributes('aria-keyshortcuts')).toBe('Alt+W');
   expect(w.get('#day-desktop').attributes('aria-keyshortcuts')).toBe('Alt+Q');
   expect(w.text()).not.toContain('Ctrl + Alt + B');
   expect(w.get('details').attributes('open')).toBeUndefined();
   w.unmount();
 });
 it('keeps the new wallpaper mapping when hotkeys are disabled',async()=>{
   invoke.mockResolvedValue({...snapshot().theme,shortcuts:false});
   const w=mount(AppearancePage);await flushPromises();
   expect(w.get('#dark-desktop').attributes('aria-keyshortcuts')).toBeUndefined();
   expect(w.text()).not.toContain('Alt + W');
   await w.get('#dark-desktop').trigger('click');await flushPromises();
   expect(invoke).toHaveBeenCalledWith('set_dark_mode',{dark:true});
   w.unmount();
 });
});
