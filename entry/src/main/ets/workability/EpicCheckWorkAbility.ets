// EpicCheckWorkAbility.ets —— 后台“新免费检测”任务。
// 由用户开启首页“新免费提醒”开关后，通过 workScheduler.startWork 注册；
// 系统按周期与电量/网络等条件在后台拉起本 Extension，拉取 EPIC 接口，
// 若发现“现在免费”里有已见名单之外的新增游戏，则发系统通知。

import { WorkSchedulerExtensionAbility, workScheduler } from '@kit.BackgroundTasksKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import {
  readSeen,
  saveSeen,
  freshTitles,
  mergeSeen,
  parseFree,
  parseDiagText,
  requestFreeText,
  publishFreeNotice,
  publishTextNotice,
  readClaimed,
  readOwned,
  readEndingKeys,
  saveEndingKeys,
  endingKeys,
  endingSoonTitles,
  normTitle,
  NOTICE_ENDING_ID,
  NOTICE_WEEKLY_ID,
  readWeeklyOn,
  readWeeklyDoneKey,
  saveWeeklyDoneKey,
  weeklyEditionKey,
  GameItem
} from '../common/EpicFree';
import { recordFreeNow } from '../common/FreeHistory';

const DOMAIN: number = 0x0000;
const TAG: string = 'EpicCheckWork';

export default class EpicCheckWorkAbility extends WorkSchedulerExtensionAbility {
  onWorkStart(work: workScheduler.WorkInfo): void {
    hilog.info(DOMAIN, TAG, 'onWorkStart workId=%{public}d', work.workId);
    // 系统每次拉起都执行一轮检测；不 await，避免阻塞调度回调
    this.doCheck();
  }

  onWorkStop(work: workScheduler.WorkInfo): void {
    hilog.info(DOMAIN, TAG, 'onWorkStop workId=%{public}d', work.workId);
  }

  // 单轮检测：读名单 → 拉接口 → 解析 → 对新增发通知 → 更新名单
  private async doCheck(): Promise<void> {
    try {
      const ctx: common.Context = this.context;
      // “每周四更新提醒”：每期（以周四为界）首次被后台任务触发时发一条通知，同一期不重复提醒
      try {
        await this.checkWeeklyRemind(ctx);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'weekly remind check failed');
      }
      const seen: string[] = await readSeen(ctx);
      const text: string = await requestFreeText();
      const lists = parseFree(text);
      if (lists === null) {
        hilog.warn(DOMAIN, TAG, 'payload invalid, skip');
        return;
      }
      // 解析诊断写入 hilog：接口字段/类型变化导致列表为空时，日志里能直接看到被过滤条目的分布
      hilog.info(DOMAIN, TAG, 'parse ok: now=%{public}d soon=%{public}d %{public}s',
        lists.nowArr.length, lists.soonArr.length, parseDiagText(lists));
      if (lists.nowArr.length === 0 && lists.soonArr.length === 0 && lists.total > 0) {
        hilog.warn(DOMAIN, TAG, 'API returned %{public}d elements but none usable, parser rules may be outdated: %{public}s',
          lists.total, parseDiagText(lists));
      }
      const nowArr: GameItem[] = lists.nowArr;
      if (nowArr.length === 0) {
        return;
      }
      // 从未建档（例如新装后先触发的是后台任务）只存档、不打扰；
      // 已有名单后，仅对真正新增的免费游戏发通知
      if (seen.length > 0) {
        const fresh: string[] = freshTitles(nowArr, seen);
        if (fresh.length > 0) {
          await publishFreeNotice(fresh, false);
          hilog.info(DOMAIN, TAG, 'notify new free, count=%{public}d', fresh.length);
        }
      }
      const merged: string[] = mergeSeen(seen, nowArr);
      if (merged.length !== seen.length) {
        await saveSeen(ctx, merged);
      }
      // 临期提醒：24 小时内结束免费且仍未入库的游戏 → 提醒一次（按“标题|截止时刻”去重）
      try {
        await this.checkEndingSoon(ctx, nowArr);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'ending check failed');
      }
      // 无论是否新增，都把这批“现在免费”并入历史存档（重复检测会自动去重）
      await recordFreeNow(ctx, nowArr);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'doCheck failed: %{public}s', JSON.stringify(e));
    }
  }

  // 每周更新提醒：开关开启且本期（周四起算的免费周）尚未提醒过 → 发通知并按期次去重。
  // 走系统通知而非提醒代理，避免提醒配额/通知槽限制导致开关无法开启。
  private async checkWeeklyRemind(ctx: common.Context): Promise<void> {
    const on: boolean = await readWeeklyOn(ctx);
    if (!on) {
      return;
    }
    const key: string = weeklyEditionKey(Date.now());
    const done: string = await readWeeklyDoneKey(ctx);
    if (done === key) {
      return;
    }
    const ok: boolean = await publishTextNotice(NOTICE_WEEKLY_ID, 'EPIC 每周免费已更新',
      '本周免费游戏已上新，打开 EPIC喜加一 一键领取', '每周四更新');
    if (ok) {
      await saveWeeklyDoneKey(ctx, key);
      hilog.info(DOMAIN, TAG, 'notify weekly update, edition=%{public}s', key);
    }
  }

  // 免费即将结束提醒：把本地已领取 + 账号已拥有标题归一化成集合，
  // 找出 24h 内截止且未入库、本期未提醒过的游戏发一条通知，并只保留当前这期的去重键。
  private async checkEndingSoon(ctx: common.Context, nowArr: GameItem[]): Promise<void> {
    const now: number = Date.now();
    const ownedNorm: Set<string> = new Set<string>();
    const claimed: string[] = await readClaimed(ctx);
    const owned: string[] = await readOwned(ctx);
    for (let i = 0; i < claimed.length; i++) {
      const n: string = normTitle(claimed[i]);
      if (n.length > 0) {
        ownedNorm.add(n);
      }
    }
    for (let i = 0; i < owned.length; i++) {
      const n: string = normTitle(owned[i]);
      if (n.length > 0) {
        ownedNorm.add(n);
      }
    }
    const done: string[] = await readEndingKeys(ctx);
    const fresh: string[] = endingSoonTitles(nowArr, ownedNorm, done, now);
    if (fresh.length > 0) {
      await publishTextNotice(NOTICE_ENDING_ID, '免费即将结束',
        '《' + fresh.join('》《') + '》将在 24 小时内结束免费，还没领取的快去领', '打开 EPIC喜加一 一键领取');
      hilog.info(DOMAIN, TAG, 'notify ending soon, count=%{public}d', fresh.length);
    }
    // 只保留当前这期的去重键（上期已结束的自动清掉，避免存档无限增长）
    const cur: string[] = endingKeys(nowArr, now);
    if (JSON.stringify(cur) !== JSON.stringify(done)) {
      await saveEndingKeys(ctx, cur);
    }
  }
}
