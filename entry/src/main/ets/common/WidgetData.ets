// WidgetData.ets —— 鸿蒙桌面服务卡片（Widget）的数据构造与同步。
// 卡片由 EntryFormAbility 提供，桌面卡片与主应用共用这一份逻辑：
//  - buildWidgetData：把“现在免费 + 即将免费”列表与已领取状态转成卡片可绑定的纯文本字段；
//  - updateAllForms：主应用拉到新数据 / 领取状态变化后，主动推送更新桌面上所有卡片实例；
//  - 卡片实例 ID 与外观规格登记在 preferences（key=widgetForms），供推送与刷新时查询。

import { common } from '@kit.AbilityKit';
import { formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { GameItem, normTitle } from './EpicFree';
import { getStore } from './Store';

// preferences 键：已添加到桌面的卡片实例数组
const FORMS_KEY: string = 'widgetForms';

// 已添加的卡片实例：id=卡片实例 ID，dim=外观规格（'1*2' 为横条卡，'2*2' 为小卡，'2*4'/'4*4' 为大卡）
export interface WidgetFormRec {
  id: string;
  dim: string;
}

// 卡片绑定数据：全部为字符串（卡片页用 @LocalStorageProp 接收）
export class WidgetCardData {
  dim: string = 'small';     // 'strip' 横条卡 / 'small' 小卡 / 'large' 大/高卡
  headline: string = '';     // 主标题：如“本周 3 款免费”
  count: string = '0';       // 本期待领数量
  t1: string = '';           // 第 1 款标题
  m1: string = '';           // 第 1 款状态（已入库 / 免费至 …）
  t2: string = '';
  m2: string = '';
  t3: string = '';
  m3: string = '';
  sub: string = '';          // 补充行：下期免费或操作提示
  updated: string = '';      // 更新时间 / 刷新提示
  empty: string = '1';       // '1'=无数据（展示引导空态）
}

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

// 毫秒时间 → 卡面展示用 "M-d HH:mm"（跨年份带上年份）
function fmtCardTime(ms: number): string {
  if (!isFinite(ms) || ms <= 0) {
    return '';
  }
  const d = new Date(ms);
  const head: string = d.getFullYear() !== new Date().getFullYear() ? d.getFullYear() + '-' : '';
  return head + (d.getMonth() + 1) + '-' + d.getDate() + ' ' + pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}

// 系统卡片尺寸枚举（want 参数里的 FormDimension）→ 存储用规格字符串
export function dimOfFormDimension(v: Object | undefined): string {
  if (typeof v === 'number') {
    const n: number = v as number;
    if (n === formInfo.FormDimension.Dimension_2_4) {
      return '2*4';
    }
    if (n === formInfo.FormDimension.Dimension_4_4) {
      return '4*4';
    }
    if (n === formInfo.FormDimension.Dimension_1_2) {
      return '1*2';
    }
  }
  return '2*2';
}

// 构造卡片数据：把“现在免费”前 3 款映射到 3 个坑位，已入库（本地领取 + 账号已拥有）标“已入库”
export function buildWidgetData(nowArr: GameItem[], soonArr: GameItem[], dim: string, updatedAt: number,
  claimedTitles: string[], ownedTitles: string[]): WidgetCardData {
  const data: WidgetCardData = new WidgetCardData();
  if (dim === '1*2') {
    data.dim = 'strip';
  } else if (dim === '2*2') {
    data.dim = 'small';
  } else {
    data.dim = 'large';
  }
  const norm: Set<string> = new Set<string>();
  for (let i = 0; i < claimedTitles.length; i++) {
    const n: string = normTitle(claimedTitles[i]);
    if (n.length > 0) {
      norm.add(n);
    }
  }
  for (let i = 0; i < ownedTitles.length; i++) {
    const n: string = normTitle(ownedTitles[i]);
    if (n.length > 0) {
      norm.add(n);
    }
  }
  const now: number = Date.now();
  let claimedCount: number = 0;
  for (let i = 0; i < nowArr.length; i++) {
    const n: string = normTitle(nowArr[i].title);
    if (n.length > 0 && norm.has(n)) {
      claimedCount++;
    }
  }
  if (nowArr.length === 0) {
    data.headline = updatedAt > 0 ? '本周暂无免费' : '正在获取本周免费…';
    data.empty = '1';
  } else if (claimedCount >= nowArr.length) {
    data.headline = '本周免费已全部领取';
    data.empty = '0';
  } else {
    data.headline = '本周 ' + nowArr.length + ' 款免费';
    data.empty = '0';
  }
  data.count = '' + (nowArr.length - claimedCount);
  const limit: number = Math.min(3, nowArr.length);
  for (let i = 0; i < limit; i++) {
    const it: GameItem = nowArr[i];
    const n: string = normTitle(it.title);
    const owned: boolean = n.length > 0 && norm.has(n);
    let meta: string = '';
    if (owned) {
      meta = '已入库';
    } else if (typeof it.endMs === 'number' && it.endMs > 0) {
      meta = it.endMs > now ? '免费至 ' + fmtCardTime(it.endMs) : '即将结束';
    } else {
      meta = '点击领取';
    }
    if (i === 0) {
      data.t1 = it.title;
      data.m1 = meta;
    } else if (i === 1) {
      data.t2 = it.title;
      data.m2 = meta;
    } else {
      data.t3 = it.title;
      data.m3 = meta;
    }
  }
  if (soonArr.length > 0) {
    const s: GameItem = soonArr[0];
    data.sub = '下期：' + s.title + ' ' + fmtCardTime(s.startMs) + ' 起免费';
  } else if (nowArr.length > 0) {
    data.sub = '点击卡片打开应用，一键领取';
  }
  data.updated = updatedAt > 0 ? '更新于 ' + fmtCardTime(updatedAt) : '尚未获取数据 · 点右上角刷新';
  return data;
}

// ================= 卡片实例登记（preferences） =================

// 读取已登记的卡片实例
export async function readWidgetForms(context: common.Context): Promise<WidgetFormRec[]> {
  try {
    const p = await getStore(context);
    const raw = p.getSync(FORMS_KEY, '[]') as string;
    const arr = JSON.parse(raw) as WidgetFormRec[];
    return arr instanceof Array ? arr : [];
  } catch (e) {
    return [];
  }
}

// 覆盖写入卡片实例列表
async function saveWidgetForms(context: common.Context, list: WidgetFormRec[]): Promise<void> {
  try {
    const p = await getStore(context);
    p.putSync(FORMS_KEY, JSON.stringify(list));
    await p.flush();
  } catch (e) {
  }
}

// 新卡片添加时登记（同 ID 去重并按最新尺寸更新）
export async function addWidgetForm(context: common.Context, id: string, dim: string): Promise<void> {
  if (id.length === 0) {
    return;
  }
  const list: WidgetFormRec[] = await readWidgetForms(context);
  for (let i = 0; i < list.length; i++) {
    if (list[i].id === id) {
      list[i].dim = dim;
      await saveWidgetForms(context, list);
      return;
    }
  }
  const rec: WidgetFormRec = { id: id, dim: dim };
  list.push(rec);
  await saveWidgetForms(context, list);
}

// 卡片被移除时注销登记
export async function removeWidgetForm(context: common.Context, id: string): Promise<void> {
  const list: WidgetFormRec[] = await readWidgetForms(context);
  const next: WidgetFormRec[] = [];
  for (let i = 0; i < list.length; i++) {
    if (list[i].id !== id) {
      next.push(list[i]);
    }
  }
  if (next.length !== list.length) {
    await saveWidgetForms(context, next);
  }
}

// 查询某张卡片的尺寸规格（未登记时按默认小卡处理）
export async function widgetDimOf(context: common.Context, id: string): Promise<string> {
  const list: WidgetFormRec[] = await readWidgetForms(context);
  for (let i = 0; i < list.length; i++) {
    if (list[i].id === id) {
      return list[i].dim;
    }
  }
  return '2*2';
}

// 把数据推送给单个卡片实例（卡片已被删除等异常静默忽略）
export async function updateWidgetForm(context: common.Context, id: string, data: WidgetCardData): Promise<void> {
  try {
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(data);
    await formProvider.updateForm(id, binding);
  } catch (e) {
    // 卡片已删除/系统暂不可用：忽略
  }
}

// 主应用调用：把最新列表 + 已领取状态推送到桌面上的所有卡片实例（没有卡片时零开销返回）
export async function updateAllForms(context: common.Context, nowArr: GameItem[], soonArr: GameItem[],
  claimedTitles: string[], ownedTitles: string[]): Promise<void> {
  try {
    const forms: WidgetFormRec[] = await readWidgetForms(context);
    if (forms.length === 0) {
      return;
    }
    const at: number = Date.now();
    for (let i = 0; i < forms.length; i++) {
      const data: WidgetCardData = buildWidgetData(nowArr, soonArr, forms[i].dim, at, claimedTitles, ownedTitles);
      await updateWidgetForm(context, forms[i].id, data);
    }
  } catch (e) {
    // 推送失败不影响主流程
  }
}
