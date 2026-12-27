// EpicFree.ets —— EPIC“每周免费游戏”抓取/解析/判新/通知的公共实现。
// Index.ets（页面）与 EpicCheckWorkAbility（WorkScheduler 后台任务）共用本模块，
// 保证“已见名单 + 新增判定 + 通知文案/ID”行为一致。

import { notificationManager } from '@kit.NotificationKit';
import { common } from '@kit.AbilityKit';
import { calendarManager } from '@kit.CalendarKit';
import { reminderAgentManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  GameItem,
  FreeLists,
  MAX_NOW,
  MAX_SOON,
  parseFree,
  parseDiagText,
  fmtDuration,
  fmtUsd,
  normTitle,
  histMatch,
  endingKeys,
  endingSoonTitles,
  endingKeyOf,
  weeklyEditionKey,
  HIST_FILTER_ALL,
  HIST_FILTER_CLAIMED,
  HIST_FILTER_UNCLAIMED
} from './FreeParse';
import { FREE_STORE, getStore } from './Store';
import { httpGetText } from './Http';

// 纯解析逻辑与数据模型已抽到 FreeParse.ets（不依赖 @kit，便于本地单元测试），
// 这里统一再导出，页面/后台任务/历史模块继续从本模块引用。
export {
  GameItem,
  FreeLists,
  MAX_NOW,
  MAX_SOON,
  parseFree,
  parseDiagText,
  FREE_STORE,
  fmtDuration,
  fmtUsd,
  normTitle,
  histMatch,
  endingKeys,
  endingSoonTitles,
  endingKeyOf,
  weeklyEditionKey,
  HIST_FILTER_ALL,
  HIST_FILTER_CLAIMED,
  HIST_FILTER_UNCLAIMED
};

// ================= 常量 =================

// EPIC 官方免 key 免费促销接口（返回纯 JSON，约 30KB）
export const API_URL: string = 'https://store-site-backend-static.ak.epicgames.com/freeGamesPromotions';
// 商店区域/语言。全球免费赠送基本同步，用美国区数据源即可。
export const API_LOCALE: string = 'en-US';
export const API_COUNTRY: string = 'US';
// 回到前台超过该间隔才自动重新拉取（毫秒）
export const REFRESH_GAP_MS: number = 5 * 60 * 1000;

// preferences 键（页面与后台任务共用同一份存档 epic_free_state，见 Store.ets）
export const SEEN_KEY: string = 'seenFree';        // 已见/已提醒过的免费游戏标题数组
export const NOTIFY_KEY: string = 'notifyEnabled'; // “新免费提醒”开关偏好
export const CLAIM_MODE_KEY: string = 'claimAuto';  // 领取方式：true=自动领取 false=跳转领取
export const GRIP_KEY: string = 'gripAdapt';        // 智感握持开关：true=按钮跟随握持手换角
export const FAB_RIGHT_KEY: string = 'fabSideRight'; // 智感握持关闭时手动固定按钮：true=右下角 false=左下角
export const GLOW_KEY: string = 'glowLevel';        // 沉浸光效强度档位：0=柔和 1=标准(默认) 2=增强
export const CLAIMED_KEY: string = 'claimedTitles'; // 自动领取已成功入库的游戏标题
export const OWNED_KEY: string = 'ownedTitles';     // 从账号「交易→购买」页同步到的“已拥有”游戏标题
export const CAL_KEY: string = 'calOn';             // “自动把即将免费加入日历”开关
export const CAL_DONE_KEY: string = 'calDone';      // 已写入系统日历的 “日程标题|开领时刻” 数组（去重用）
export const LAST_LISTS_KEY: string = 'lastFreeLists'; // 最近一次成功拉到的列表（弱网时兜底秒开）
export const LAST_MOBILE_KEY: string = 'lastMobileFree'; // 最近一次成功拉到的手机免费游戏（手机接口偶发失败时兜底）
export const FAILED_CLAIM_KEY: string = 'failedClaimTasks'; // 自动领取未成功的任务（供首页“待补领”一键重试）
export const HIDE_CLAIMED_KEY: string = 'hideClaimed';      // 游戏页隐藏已领取开关
export const WEEKLY_ON_KEY: string = 'weeklyRemindOn';      // 每周四更新提醒开关
export const WEEKLY_ID_KEY: string = 'weeklyRemindId';      // 旧版系统提醒 ID（仅用于清理历史残留）
export const WEEKLY_DONE_KEY: string = 'weeklyDoneEdition'; // 每周更新提醒已提醒过的期次键（周四日期）
export const ENDING_NOTIFIED_KEY: string = 'endingNotified'; // 已提醒过的“24h 内结束免费”去重键数组

// EPIC 登录/领取页地址（自动领取=内置网页模拟用户点“获取”，需保持 EPIC 登录态）
export const CLAIM_LOGIN_URL: string = 'https://www.epicgames.com/id/login';
export const CLAIM_STORE_URL: string = 'https://store.epicgames.com/free-games';
// 账号「交易 → 购买」页：网页端唯一能拿到本人领取/购买记录的入口。
// EPIC 官方不提供网页版游戏库（只能在启动器里看），此页会列出免费领取与购买记录，社区也用它核对是否领过。
// 必须带 lang=en-US：该页标题会按账号语言本地化（如 Mindcop 显示为“心灵警探”、
// 《Foretales》显示为“Foretales”带书名号），而应用内历史/列表标题取自 en-US 接口，
// 只有把页面也切成 en-US 才能保证两边标题一致，正确标记“已领取”。
export const CLAIM_HISTORY_URL: string = 'https://www.epicgames.com/account/transactions?productName=egs&lang=en-US';

// 手机“周免”与 PC 周免是两批不同的游戏（如 Evan's Remains 只在手机免费）。
// 手机数据由 FreeHistory 的 josephmate 全量名单（platform=android 行）提供；
// EPIC 手机接口会拦原生 http（Cloudflare 403），已不再直接请求。
// 手机免费游戏统一跳转的移动商店页（有商品 slug 时优先精确跳商品页）
export const MOBILE_STORE_URL: string = 'https://store.epicgames.com/mobile';
// GameItem.platform 的取值：手机免费游戏标 'mobile'（PC 免费缺省不标）
export const PLATFORM_MOBILE: string = 'mobile';

// 通知 ID 与 WorkScheduler 任务 ID（同应用内不与其他任务冲突即可）
export const NOTICE_ID: number = 1001;
export const NOTICE_DONE_ID: number = 1002;   // 自动领取全部完成通知
export const NOTICE_ENDING_ID: number = 1003; // 免费即将结束（24h 内）提醒
export const NOTICE_WEEKLY_ID: number = 1004; // 每周四更新周期提醒的通知 ID
export const WORK_ID: number = 201;
// 后台检测 Extension 注册名（必须与 module.json5 extensionAbilities 里的 name 一致）
export const WORK_ABILITY: string = 'EpicCheckWorkAbility';
// 周期任务建议间隔（毫秒）。系统还会按应用活跃分组进一步限制实际触发频率。
export const CHECK_CYCLE_MS: number = 12 * 60 * 60 * 1000;

// ================= 数据模型（仅本模块使用） =================

// 弱网兜底缓存：最近一次成功拉到的列表（结构同 FreeLists，另记存档时刻便于诊断）
export interface LastLists {
  nowArr: GameItem[];
  soonArr: GameItem[];
  at: number;
}

// 自动领取任务项：t=游戏名，url=官方领取页
export interface ClaimTask {
  t: string;
  url: string;
}

// ================= 抓取 =================

// PC 每周免费促销接口。
// 统一走 Http.ets：连接 5s / 读取 10s / 整体 12s 看门狗，
// 极差网络下若连接半开、响应迟迟不回来也会强制按失败收尾，避免一直“加载中”。
export function requestFreeText(): Promise<string> {
  return httpGetText(
    API_URL + '?locale=' + API_LOCALE + '&country=' + API_COUNTRY + '&allowCountries=' + API_COUNTRY,
    {
      connectTimeout: 5000,
      readTimeout: 10000,
      guardMs: 12000,
      label: 'EPIC 接口请求'
    }
  );
}

// 两位补零：日历文案格式化用
function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

// ================= 已见名单（本地持久化） =================

// 读取“已见免费游戏标题”，异常时返回空数组
export async function readSeen(context: common.Context): Promise<string[]> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(SEEN_KEY, '[]') as string;
    const arr = JSON.parse(raw) as string[];
    return arr instanceof Array ? arr : [];
  } catch (e) {
    return [];
  }
}

// 覆盖写入“已见名单”（拉取成功后调用，避免同一游戏反复提醒）
export async function saveSeen(context: common.Context, list: string[]): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(SEEN_KEY, JSON.stringify(list));
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 存档“最近一次成功拉到的列表”，供弱网/离线时秒开兜底（每次拉取成功后写入）
export async function saveLastLists(context: common.Context, nowArr: GameItem[], soonArr: GameItem[]): Promise<void> {
  try {
    const p = await getStore(context);
    const save: LastLists = { nowArr: nowArr, soonArr: soonArr, at: Date.now() };
    p.putSync(LAST_LISTS_KEY, JSON.stringify(save));
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取“最近一次成功拉到的列表”；无缓存或数据损坏返回 null
export async function readLastLists(context: common.Context): Promise<LastLists | null> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(LAST_LISTS_KEY, '') as string;
    if (raw.length === 0) {
      return null;
    }
    const obj = JSON.parse(raw) as LastLists;
    if (!(obj.nowArr instanceof Array) || !(obj.soonArr instanceof Array)) {
      return null;
    }
    return obj;
  } catch (e) {
    return null;
  }
}

// 存档“最近一次成功拉到的手机免费游戏”，供名单源暂缺/弱网时兜底
export async function saveLastMobile(context: common.Context, mobileArr: GameItem[]): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(LAST_MOBILE_KEY, JSON.stringify(mobileArr));
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取“最近一次成功拉到的手机免费游戏”；无缓存或数据损坏返回空数组
export async function readLastMobile(context: common.Context): Promise<GameItem[]> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(LAST_MOBILE_KEY, '') as string;
    if (raw.length === 0) {
      return [];
    }
    const arr = JSON.parse(raw) as GameItem[];
    return arr instanceof Array ? arr : [];
  } catch (e) {
    return [];
  }
}

// 读取“新免费提醒”开关偏好
export async function readNotifyEnabled(context: common.Context): Promise<boolean> {
  try {
    const p = await getStore(context);
    const v = p.getSync(NOTIFY_KEY, false);
    return v === true;
  } catch (e) {
    return false;
  }
}

// 写入“新免费提醒”开关偏好
export async function saveNotifyEnabled(context: common.Context, on: boolean): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(NOTIFY_KEY, on);
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取“领取方式”偏好（true=自动领取，false=跳转领取）
export async function readClaimAuto(context: common.Context): Promise<boolean> {
  try {
    const p = await getStore(context);
    const v = p.getSync(CLAIM_MODE_KEY, false);
    return v === true;
  } catch (e) {
    return false;
  }
}

// 写入“领取方式”偏好
export async function saveClaimAuto(context: common.Context, on: boolean): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(CLAIM_MODE_KEY, on);
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取“智感握持”开关偏好（默认开启：悬浮按钮跟随左右手握持自动换角）
export async function readGripAdapt(context: common.Context): Promise<boolean> {
  try {
    const p = await getStore(context);
    const v = p.getSync(GRIP_KEY, true);
    return v !== false;
  } catch (e) {
    return true;
  }
}

// 写入“智感握持”开关偏好
export async function saveGripAdapt(context: common.Context, on: boolean): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(GRIP_KEY, on);
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取“智感握持”手动固定角偏好（默认右下角，仅智感握持关闭时生效）
export async function readFabRight(context: common.Context): Promise<boolean> {
  try {
    const p = await getStore(context);
    const v = p.getSync(FAB_RIGHT_KEY, true);
    return v !== false;
  } catch (e) {
    return true;
  }
}

// 写入“智感握持”手动固定角偏好
export async function saveFabRight(context: common.Context, right: boolean): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(FAB_RIGHT_KEY, right);
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取“沉浸光效强度”档位偏好（0=柔和 1=标准 2=增强；默认标准档）
export async function readGlowLevel(context: common.Context): Promise<number> {
  try {
    const p = await getStore(context);
    const v = p.getSync(GLOW_KEY, 1) as number;
    if (v === 0 || v === 1 || v === 2) {
      return v;
    }
  } catch (e) {
  }
  return 1;
}

// 写入“沉浸光效强度”档位偏好
export async function saveGlowLevel(context: common.Context, level: number): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(GLOW_KEY, level);
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取“已自动领取成功”的游戏标题数组
export async function readClaimed(context: common.Context): Promise<string[]> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(CLAIMED_KEY, '[]') as string;
    const arr = JSON.parse(raw) as string[];
    return arr instanceof Array ? arr : [];
  } catch (e) {
    return [];
  }
}

// 将若干游戏标记为“已成功领取”（去重后覆盖写入）
export async function markClaimed(context: common.Context, titles: string[]): Promise<void> {
  try {
    const cur: string[] = await readClaimed(context);
    for (let i = 0; i < titles.length; i++) {
      const t: string = titles[i];
      if (t.length > 0 && cur.indexOf(t) < 0) {
        cur.push(t);
      }
    }
    const p = await getStore(context);
    p.putSync(CLAIMED_KEY, JSON.stringify(cur));
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取从账号「交易→购买」页同步到的“已拥有”游戏标题数组
export async function readOwned(context: common.Context): Promise<string[]> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(OWNED_KEY, '[]') as string;
    const arr = JSON.parse(raw) as string[];
    return arr instanceof Array ? arr : [];
  } catch (e) {
    return [];
  }
}

// 覆盖写入“已拥有”游戏标题（账号同步结果，整体替换而非累加）
export async function saveOwned(context: common.Context, titles: string[]): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(OWNED_KEY, JSON.stringify(titles));
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// ================= 待补领任务（自动领取失败持久化） =================

// 读取“自动领取未成功”的任务列表；异常返回空数组
export async function readFailedTasks(context: common.Context): Promise<ClaimTask[]> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(FAILED_CLAIM_KEY, '[]') as string;
    const arr = JSON.parse(raw) as ClaimTask[];
    return arr instanceof Array ? arr : [];
  } catch (e) {
    return [];
  }
}

// 记录一条失败任务（同标题去重并刷新领取地址；重试成功后在 Claim 页移除）
export async function addFailedTask(context: common.Context, task: ClaimTask): Promise<void> {
  try {
    const cur: ClaimTask[] = await readFailedTasks(context);
    let exists: boolean = false;
    for (let i = 0; i < cur.length; i++) {
      if (cur[i].t === task.t) {
        cur[i].url = task.url;
        exists = true;
        break;
      }
    }
    if (!exists) {
      const one: ClaimTask = { t: task.t, url: task.url };
      cur.push(one);
    }
    const p = await getStore(context);
    p.putSync(FAILED_CLAIM_KEY, JSON.stringify(cur));
    await p.flush();
  } catch (e) {
    // 存档失败不阻断领取流程
  }
}

// 移除已成功（或已在库）的补领任务
export async function removeFailedTask(context: common.Context, title: string): Promise<void> {
  try {
    const cur: ClaimTask[] = await readFailedTasks(context);
    const next: ClaimTask[] = [];
    for (let i = 0; i < cur.length; i++) {
      if (cur[i].t !== title) {
        next.push(cur[i]);
      }
    }
    if (next.length === cur.length) {
      return;
    }
    const p = await getStore(context);
    p.putSync(FAILED_CLAIM_KEY, JSON.stringify(next));
    await p.flush();
  } catch (e) {
    // 存档失败不阻断领取流程
  }
}

// ================= “隐藏已领取”开关 =================

// 读取“游戏页隐藏已领取”开关偏好
export async function readHideClaimed(context: common.Context): Promise<boolean> {
  try {
    const p = await getStore(context);
    return p.getSync(HIDE_CLAIMED_KEY, false) === true;
  } catch (e) {
    return false;
  }
}

// 写入“游戏页隐藏已领取”开关偏好
export async function saveHideClaimed(context: common.Context, on: boolean): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(HIDE_CLAIMED_KEY, on);
    await p.flush();
  } catch (e) {
  }
}

// ================= 每周四更新提醒（系统周期提醒） =================
// 用 reminderAgentManager 的 ALARM 型提醒：每周四 23:00 触发一次，不依赖应用存活与联网。
// 需要模块声明 ohos.permission.PUBLISH_AGENT_REMINDER（system_grant 普通权限，安装即授予）。

// 读取“每周四更新提醒”开关偏好
export async function readWeeklyOn(context: common.Context): Promise<boolean> {
  try {
    const p = await getStore(context);
    return p.getSync(WEEKLY_ON_KEY, false) === true;
  } catch (e) {
    return false;
  }
}

// 清理本应用已发布的全部提醒（含旧版本切换时遗留、未登记 ID 的孤儿提醒），释放系统提醒配额
async function clearAllReminders(): Promise<void> {
  try {
    await reminderAgentManager.cancelAllReminders();
  } catch (e) {
    // 清理失败不阻断后续发布
  }
}

// 开启“每周四更新提醒”：不再依赖系统提醒代理（其配额常报 1700002 且受通知槽限制），
// 改为持久化开关 + 复用已有后台周期任务（EpicCheckWorkAbility）在每期（周四）首次触发时发通知。
// 同时顺手清理旧版本可能遗留的系统提醒；成功返回空串。
export async function enableWeeklyRemind(context: common.Context): Promise<string> {
  try {
    await clearAllReminders();
    const p = await getStore(context);
    p.putSync(WEEKLY_ON_KEY, true);
    p.putSync(WEEKLY_ID_KEY, 0);
    await p.flush();
    return '';
  } catch (e) {
    const err = e as BusinessError;
    const msg: string = err !== undefined && err !== null && err.message ? err.message : '';
    return msg.length > 0 ? msg : '保存每周提醒开关失败';
  }
}

// 关闭“每周四更新提醒”：清开关并尽力取消旧版本遗留的系统提醒
export async function disableWeeklyRemind(context: common.Context): Promise<void> {
  try {
    const p = await getStore(context);
    const id = p.getSync(WEEKLY_ID_KEY, 0) as number;
    if (typeof id === 'number' && id > 0) {
      try {
        await reminderAgentManager.cancelReminder(id);
      } catch (e) {
      }
    }
    await clearAllReminders();
    p.putSync(WEEKLY_ON_KEY, false);
    p.putSync(WEEKLY_ID_KEY, 0);
    await p.flush();
  } catch (e) {
  }
}

// 读取“每周更新提醒”已提醒过的期次键（周四日期）；没提醒过返回空串
export async function readWeeklyDoneKey(context: common.Context): Promise<string> {
  try {
    const p = await getStore(context);
    const v = p.getSync(WEEKLY_DONE_KEY, '') as string;
    return typeof v === 'string' ? v : '';
  } catch (e) {
    return '';
  }
}

// 写入“每周更新提醒”已提醒过的期次键
export async function saveWeeklyDoneKey(context: common.Context, key: string): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(WEEKLY_DONE_KEY, key);
    await p.flush();
  } catch (e) {
  }
}

// ================= 通用系统通知（领取完成 / 临期提醒） =================

// 发布一条纯文本通知：系统通知未开启时静默跳过（返回 false）；
// 供自动领取完成、免费即将结束等场景复用（后台任务调用无需授权弹窗）。
export async function publishTextNotice(id: number, title: string, text: string,
  additionalText: string): Promise<boolean> {
  try {
    const enabled: boolean = await notificationManager.isNotificationEnabled();
    if (!enabled) {
      return false;
    }
    const req: notificationManager.NotificationRequest = {
      id: id,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: title,
          text: text,
          additionalText: additionalText
        }
      }
    };
    await notificationManager.publish(req);
    return true;
  } catch (e) {
    return false;
  }
}

// ================= 临期提醒去重键存档 =================

// 读取已提醒过的“24h 内结束免费”去重键数组
export async function readEndingKeys(context: common.Context): Promise<string[]> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(ENDING_NOTIFIED_KEY, '[]') as string;
    const arr = JSON.parse(raw) as string[];
    return arr instanceof Array ? arr : [];
  } catch (e) {
    return [];
  }
}

// 覆盖写入临期提醒去重键数组
export async function saveEndingKeys(context: common.Context, keys: string[]): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(ENDING_NOTIFIED_KEY, JSON.stringify(keys));
    await p.flush();
  } catch (e) {
  }
}

// ================= 判新与合并 =================

// 本次“现在免费”里、尚未见过的标题（最多取前 5 个）
export function freshTitles(nowArr: GameItem[], seen: string[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < nowArr.length; i++) {
    if (out.length >= 5) {
      break;
    }
    const t = nowArr[i].title;
    if (t.length > 0 && seen.indexOf(t) < 0 && out.indexOf(t) < 0) {
      out.push(t);
    }
  }
  return out;
}

// 将本次“现在免费”全部并入已见名单（返回新数组）
export function mergeSeen(seen: string[], nowArr: GameItem[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < seen.length; i++) {
    out.push(seen[i]);
  }
  for (let i = 0; i < nowArr.length; i++) {
    const t = nowArr[i].title;
    if (t.length > 0 && out.indexOf(t) < 0) {
      out.push(t);
    }
  }
  return out;
}

// ================= 系统通知 =================

// 发布“EPIC 有新免费游戏”通知。
// requestPermission=true（前台页面调用）：通知未开启时主动请求授权（需传前台 UIAbilityContext）；
// requestPermission=false（后台任务调用）：未开启则静默跳过，避免后台弹窗。
export async function publishFreeNotice(titles: string[], requestPermission: boolean,
  abilityCtx?: common.UIAbilityContext): Promise<void> {
  try {
    const enabled: boolean = await notificationManager.isNotificationEnabled();
    if (!enabled) {
      if (!requestPermission || abilityCtx === undefined) {
        return;
      }
      await notificationManager.requestEnableNotification(abilityCtx);
    }
    const req: notificationManager.NotificationRequest = {
      id: NOTICE_ID,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: 'EPIC 有新免费游戏啦',
          text: '本周新增免费：' + titles.join('、') + '，快去领取',
          additionalText: '打开应用可一键跳转领取'
        }
      }
    };
    await notificationManager.publish(req);
  } catch (e) {
    // 通知接口异常继续向上抛：前台调用方会据此提示用户，后台任务静默忽略
    throw e as Error;
  }
}

// ================= 系统日历：把“即将免费”按“开领时刻”写成日程 =================
// 开关开启后：每次拉到“即将免费”列表，就为还没写过的游戏在“开领那一刻”建一条定时
// 日程，提醒设在日程开始时（reminderTime [0]）＝精确开领时刻；重复刷新按
// “标题|开领时刻” 去重，不会反复建日程。
// 注意：EPIC 开领时刻多为北京时间 23:00（夏令时）或次日 00:00（冬令时），
// 所以不能写成“开领日全天日程 + 上午提醒”——那会比真正开领早十几小时误报。

// 本应用自建的本地日历账号名（首次写入时创建，之后按账号复用）
const CAL_ACCOUNT_NAME: string = 'epic_free_cal';

// 开领日程时长：开领时刻起半小时的标记块（提醒落在块首，即开领那一刻）
const CAL_EVENT_MS: number = 30 * 60 * 1000;

// 毫秒时刻所在“当天 00:00”（本地时区，算同一天边界用）
export function dayStartMs(ms: number): number {
  const d = new Date(ms);
  d.setHours(0, 0, 0, 0);
  return d.getTime();
}

// 毫秒时刻所在“当天 23:59:59”（本地时区，算同一天边界用）
export function dayEndMs(ms: number): number {
  const d = new Date(ms);
  d.setHours(23, 59, 59, 0);
  return d.getTime();
}

// 开领时刻中文文案（M月d日 HH:mm），写进日程描述便于看精确时间
function fmtFreeAt(ms: number): string {
  const d = new Date(ms);
  return (d.getMonth() + 1) + '月' + d.getDate() + '日 ' + pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}

// 读取“自动把即将免费加入日历”开关偏好
export async function readCalOn(context: common.Context): Promise<boolean> {
  try {
    const p = await getStore(context);
    const v = p.getSync(CAL_KEY, false);
    return v === true;
  } catch (e) {
    return false;
  }
}

// 写入“自动把即将免费加入日历”开关偏好
export async function saveCalOn(context: common.Context, on: boolean): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(CAL_KEY, on);
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 读取“已写入日程”键数组（异常时返回空数组）
async function readCalDone(context: common.Context): Promise<string[]> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(CAL_DONE_KEY, '[]') as string;
    const arr = JSON.parse(raw) as string[];
    return arr instanceof Array ? arr : [];
  } catch (e) {
    return [];
  }
}

// 覆盖写入“已写入日程”键数组
async function saveCalDone(context: common.Context, list: string[]): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(CAL_DONE_KEY, JSON.stringify(list));
    await p.flush();
  } catch (e) {
    // 存档失败不阻断主流程
  }
}

// 删除本应用日历里“同名 + 同一天”的旧日程：
// 旧版本按“开领日全天日程 + 上午提醒”写过年内同一期（起点是当天 0 点，也可能与冬令时开领时刻撞车），
// 时间不准，先清掉再按精确开领时刻重写，避免同日重复与提前误报。
async function dropStaleEvents(cal: calendarManager.Calendar, title: string, startMs: number): Promise<void> {
  try {
    const evs: calendarManager.Event[] = await cal.getEvents(
      calendarManager.EventFilter.filterByTime(dayStartMs(startMs), dayEndMs(startMs)),
      ['id', 'title', 'startTime', 'isAllDay']
    );
    for (let i = 0; i < evs.length; i++) {
      const e: calendarManager.Event = evs[i];
      const id: number | undefined = e.id;
      // 现在写的一律是“非全天 + 起点＝开领时刻”；其余同名日程都是旧版本留下的
      const stale: boolean = e.isAllDay === true || e.startTime !== startMs;
      if (id === undefined || e.title !== title || !stale) {
        continue;
      }
      try {
        await cal.deleteEvent(id);
      } catch (err) {
        // 单条删除失败不阻塞后续写入
      }
    }
  } catch (e) {
    // 查询失败（无权限等）不阻塞写入
  }
}

// 把“即将免费”的开领时刻批量写成定时日程，返回本次实际新写入的条数。
// 日程块从开领时刻起，提醒（reminderTime [0]）正好落在开领那一刻，保证“到点才提醒”。
// 需要已授权 ohos.permission.WRITE_CALENDAR / READ_CALENDAR，无权限或失败静默返回 0。
export async function addFreeToCalendar(context: common.Context, items: GameItem[]): Promise<number> {
  if (items.length === 0) {
    return 0;
  }
  let added: number = 0;
  try {
    const manager = calendarManager.getCalendarManager(context);
    const account: calendarManager.CalendarAccount = {
      name: CAL_ACCOUNT_NAME,
      type: calendarManager.CalendarType.LOCAL,
      displayName: 'EPIC喜加一'
    };
    // 复用本应用自建的本地日历；不存在（首次/被用户删除）时新建一个
    let cal: calendarManager.Calendar | null = null;
    try {
      cal = await manager.getCalendar(account);
    } catch (e) {
      cal = await manager.createCalendar(account);
    }
    if (cal === null) {
      return 0;
    }
    try {
      await cal.setConfig({ enableReminder: true });
    } catch (e) {
      // 配置失败不影响写日程
    }
    const done: string[] = await readCalDone(context);
    for (let i = 0; i < items.length; i++) {
      const it: GameItem = items[i];
      const start: number = it.startMs;
      // 开领时刻缺失/解析失败的档期不写日程（避免落到 1970 或无效时间）
      if (!(start > 0)) {
        continue;
      }
      const evTitle: string = 'EPIC免费开领：《' + it.title + '》';
      const key: string = evTitle + '|' + start;
      if (done.indexOf(key) >= 0) {
        continue;
      }
      await dropStaleEvents(cal, evTitle, start);
      const ev: calendarManager.Event = {
        type: calendarManager.EventType.NORMAL,
        title: evTitle,
        // 定时日程（非全天）：起点＝精确开领时刻，不是当天 0 点
        startTime: start,
        endTime: start + CAL_EVENT_MS,
        isAllDay: false,
        // 提前 0 分钟＝日程开始时提醒，即开领那一刻
        reminderTime: [0],
        description: '该游戏将于 ' + fmtFreeAt(start) +
          ' 在 EPIC 商店免费开领，打开 EPIC喜加一 可一键领取'
      };
      try {
        await cal.addEvent(ev);
        done.push(key);
        added++;
      } catch (e) {
        // 单条失败不阻塞其余游戏
      }
    }
    if (added > 0) {
      await saveCalDone(context, done);
    }
  } catch (e) {
    added = 0;
  }
  return added;
}
