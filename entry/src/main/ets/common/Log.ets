// Log.ets —— 应用运行日志的持久化读写。
// 关键流程（免费列表拉取、手机限免、自动领取判定）会往里追加带时间戳的日志，
// 用户可在“设置 → 运行日志”里查看、复制发给开发者排查，或一键清空。
// IO 优化：进程内只从 preferences 读盘一次并常驻缓存，追加只改内存；
// 写盘按 LOG_FLUSH_DELAY_MS 合并批量执行（原先每追加一条都要读整份 JSON → 改数组 → 写回 → flush）。

import { common } from '@kit.AbilityKit';
import { getStore } from './Store';

// 日志存档键与最多保留条数
const LOG_KEY: string = 'appLogs';
const LOG_MAX: number = 500;
// 批量写盘合并窗口（毫秒）：窗口内的多次追加只触发一次 JSON 序列化 + flush
const LOG_FLUSH_DELAY_MS: number = 1200;

// 单条日志：t=毫秒时间戳，tag=来源标签，msg=内容
export interface LogEntry {
  t: number;
  tag: string;
  msg: string;
}

// 进程内日志缓存：null 表示尚未从磁盘加载
let logCache: LogEntry[] | null = null;
// 首次加载中的 Promise：并发追加时共享一次读盘，避免互相覆盖
let loadPromise: Promise<LogEntry[]> | null = null;
// 内存里有尚未写盘的新增/改动
let logDirty: boolean = false;
// 批量写盘定时器（-1 表示没有待触发的写盘）
let flushTimer: number = -1;
// 正在执行的写盘任务（单飞，避免并发写盘乱序）
let flushing: Promise<void> | null = null;

async function ensureLoaded(context: common.Context): Promise<LogEntry[]> {
  if (logCache !== null) {
    return logCache;
  }
  if (loadPromise !== null) {
    return loadPromise;
  }
  loadPromise = (async (): Promise<LogEntry[]> => {
    let arr: LogEntry[] = [];
    try {
      const p = await getStore(context);
      const raw = p.getSync(LOG_KEY, '[]') as string;
      const parsed = JSON.parse(raw) as LogEntry[];
      arr = parsed instanceof Array ? parsed : [];
    } catch (e) {
      arr = [];
    }
    logCache = arr;
    return arr;
  })();
  return loadPromise;
}

// 把内存里的最新日志写回磁盘；写盘期间又有新追加时会再补写一轮
async function writeNow(context: common.Context): Promise<void> {
  if (flushing !== null) {
    return flushing;
  }
  const task: Promise<void> = (async (): Promise<void> => {
    try {
      while (logDirty) {
        logDirty = false;
        const snapshot: string = JSON.stringify(logCache !== null ? logCache : []);
        try {
          const p = await getStore(context);
          p.putSync(LOG_KEY, snapshot);
          await p.flush();
        } catch (e) {
          // 写盘失败：保留脏标记，等下次追加/手动 flush 再试
          logDirty = true;
          break;
        }
      }
    } finally {
      flushing = null;
    }
  })();
  flushing = task;
  return task;
}

// 追加一条日志：只更新内存并安排延迟写盘，写失败静默忽略、不阻断主流程
export async function appendLog(context: common.Context, tag: string, msg: string): Promise<void> {
  try {
    const arr: LogEntry[] = await ensureLoaded(context);
    const entry: LogEntry = { t: Date.now(), tag: tag, msg: msg };
    arr.push(entry);
    if (arr.length > LOG_MAX) {
      arr.splice(0, arr.length - LOG_MAX);
    }
    logDirty = true;
    if (flushTimer < 0) {
      flushTimer = setTimeout(() => {
        flushTimer = -1;
        writeNow(context).catch(() => {
        });
      }, LOG_FLUSH_DELAY_MS);
    }
  } catch (e) {
    // 写日志失败不影响主流程
  }
}

// 立即把待写日志落盘（页面销毁前/需要确保日志已持久化时调用）
export async function flushLogs(context: common.Context): Promise<void> {
  if (flushTimer >= 0) {
    clearTimeout(flushTimer);
    flushTimer = -1;
  }
  if (logCache === null && !logDirty) {
    return;
  }
  await writeNow(context);
}

// 读取全部日志（按写入时间正序，返回副本）
export async function readLogs(context: common.Context): Promise<LogEntry[]> {
  const arr: LogEntry[] = await ensureLoaded(context);
  return arr.slice();
}

// 清空全部日志
export async function clearLogs(context: common.Context): Promise<void> {
  if (flushTimer >= 0) {
    clearTimeout(flushTimer);
    flushTimer = -1;
  }
  if (flushing !== null) {
    try {
      await flushing;
    } catch (e) {
    }
  }
  logCache = [];
  logDirty = false;
  try {
    const p = await getStore(context);
    p.putSync(LOG_KEY, '[]');
    await p.flush();
  } catch (e) {
  }
}

// 把一条日志格式化为可读文本：MM-DD HH:mm:ss [tag] msg
export function formatLog(e: LogEntry): string {
  const d = new Date(e.t);
  const two = (n: number): string => (n < 10 ? '0' + n : '' + n);
  return two(d.getMonth() + 1) + '-' + two(d.getDate()) + ' ' +
    two(d.getHours()) + ':' + two(d.getMinutes()) + ':' + two(d.getSeconds()) +
    ' [' + e.tag + '] ' + e.msg;
}
