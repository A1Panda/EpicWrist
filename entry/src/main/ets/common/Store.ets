// Store.ets —— preferences 单例封装：同一个存档名在进程内只打开一次并复用实例。
// 原先 EpicFree / FreeHistory / Log / Theme 共约 40 处各自 await preferences.getPreferences(...)，
// 每次读写都走一遍打开流程；统一从这里取缓存实例，打开失败时不缓存、下次可自动重试。

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

// 应用唯一的状态存档名（已见名单、历史、封面缓存、设置、运行日志等都在这一份 preferences 里）
export const FREE_STORE: string = 'epic_free_state';

// 异步实例缓存：key = 存档名
const storePromises: Map<string, Promise<preferences.Preferences>> = new Map<string, Promise<preferences.Preferences>>();
// 同步实例缓存：供启动首帧前（如 EntryAbility.onCreate 读主题）同步使用
const storeSync: Map<string, preferences.Preferences> = new Map<string, preferences.Preferences>();

// 异步取（推荐）：同一存档名复用同一个 Promise/实例
export function getStore(context: common.Context, name: string = FREE_STORE): Promise<preferences.Preferences> {
  const cached: Promise<preferences.Preferences> | undefined = storePromises.get(name);
  if (cached !== undefined) {
    return cached;
  }
  const onFail = (e: Error): preferences.Preferences => {
    // 打开失败不缓存，允许下次调用重试
    storePromises.delete(name);
    throw e;
  };
  const p: Promise<preferences.Preferences> = preferences.getPreferences(context, { name: name }).catch(onFail);
  storePromises.set(name, p);
  return p;
}

// 同步取：仅用于必须同步读写的启动阶段（Theme 读写主题偏好）
export function getStoreSync(context: common.Context, name: string = FREE_STORE): preferences.Preferences {
  const cached: preferences.Preferences | undefined = storeSync.get(name);
  if (cached !== undefined) {
    return cached;
  }
  try {
    const p: preferences.Preferences = preferences.getPreferencesSync(context, { name: name });
    storeSync.set(name, p);
    return p;
  } catch (e) {
    // 同步打开失败向上抛，由调用方兜底（Theme 读取主题偏好处已 try/catch）
    throw e as Error;
  }
}
