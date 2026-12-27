// FreeParse.ets —— EPIC 免费促销接口的纯解析逻辑（不依赖任何 @kit，可被本地单元测试直接导入）。
// EpicFree.ets 统一再导出本模块的类型与函数，页面/后台任务继续从 EpicFree 引用；
// 接口返回结构变化（如 offerType 新增取值）时，改这里并补 entry/src/test/FreeParse.test.ets。

// ================= 数据模型 =================

// 列表条目：title=游戏名，sub=副标题，img=封面图 URL，claim=官方领取页 URL（空则不可领取），
// startMs=（即将免费按此排序）开领时刻，endMs=该期免费截止时刻（可选，历史记录用）
// platform=平台标记（'mobile' 为 Android 手机免费游戏，缺省为 PC 每周免费）
// originalPrice=原价（单位：分，如 1999 表示 $19.99；接口缺失或为 0 时不填），用于“已领取统计省下金额”
export interface GameItem {
  title: string;
  sub: string;
  img: string;
  claim: string;
  startMs: number;
  endMs?: number;
  platform?: string;
  originalPrice?: number;
}

export interface FreeLists {
  nowArr: GameItem[];
  soonArr: GameItem[];
  // 解析诊断：只供调用方写运行日志、定位接口字段变化，不参与业务逻辑
  total: number;        // elements 总数
  picked: number;       // 计入 nowArr/soonArr 的条数
  noPromo: number;      // 游戏但无促销信息的条数
  nonGame: number;      // 无标题、非游戏类型（皮肤/DLC/未识别的 offerType）被过滤的条数
  noFreeOffer: number;  // 是游戏但本期没有 100% 折扣档期的条数
  skippedTypes: string; // 被过滤条目的 offerType 分布，如 "OTHERS×2、DLC×1"
}

// EPIC 返回 JSON 结构（只声明用到的字段）
interface DiscountSetting {
  discountPercentage: number;
}

interface KeyImage {
  type?: string;
  url?: string;
}

// 价格结构：totalPrice.originalPrice 为原价（分），免费档期时 discountPrice 为 0
interface TotalPrice {
  originalPrice?: number;
  discountPrice?: number;
  currencyCode?: string;
}

interface Price {
  totalPrice?: TotalPrice;
}

interface PromoOffer {
  startDate: string;
  endDate: string;
  discountSetting?: DiscountSetting;
}

interface PromoGroup {
  promotionalOffers?: PromoOffer[];
}

interface Promotions {
  promotionalOffers?: PromoGroup[];
  upcomingPromotionalOffers?: PromoGroup[];
}

// 商店页地址映射（catalogNs.mappings 里的 productHome slug 可直接拼成 /p/<slug>）
interface NsMapping {
  pageSlug?: string;
  pageType?: string;
}

interface CatalogNs {
  mappings?: NsMapping[];
}

interface ElementCategory {
  path?: string;
}

interface ElementItem {
  title?: string;
  offerType?: string;
  promotions?: Promotions;
  keyImages?: KeyImage[];
  catalogNs?: CatalogNs;
  categories?: ElementCategory[];
  productSlug?: string | null;
  urlSlug?: string;
  price?: Price;
}

interface SearchStore {
  elements?: ElementItem[];
}

interface Catalog {
  searchStore?: SearchStore;
}

interface EpicData {
  Catalog?: Catalog;
}

interface EpicResponse {
  data?: EpicData;
}

// ================= 常量 =================

// 各分区最多展示条数
export const MAX_NOW: number = 3;
export const MAX_SOON: number = 5;

// 没有产品页映射时的兜底：EPIC 免费游戏专区（已登录状态下列出本期可领取）
const CLAIM_FALLBACK: string = 'https://store.epicgames.com/free-games';
// 封面图类型优先级（横版宣传图优先，其次竖版封面，找不到再退回任意图）
const IMG_PREF: string[] = [
  'DieselStoreFrontWide',
  'OfferImageWide',
  'VaultOpened',
  'DieselGameBoxTall',
  'OfferImageTall',
  'Thumbnail'
];

// ================= 工具函数 =================

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

// 是否算“可领取主体”（排除皮肤/DLC/附加内容）
// 注意：EPIC 冬促“神秘游戏”等档期下发的 offerType 是 OTHERS（不再是 BASE_GAME/EDITION），
// 只认 offerType 会把整批条目过滤掉导致列表为空；这类条目改看 categories 是否归在 games 下。
function isGameType(el: ElementItem): boolean {
  const type: string | undefined = el.offerType;
  if (type === 'BASE_GAME' || type === 'EDITION' || type === 'BUNDLE') {
    return true;
  }
  if (type === 'OTHERS' && el.categories) {
    for (let i = 0; i < el.categories.length; i++) {
      if (el.categories[i].path === 'games') {
        return true;
      }
    }
  }
  return false;
}

// 从 keyImages 里按优先级挑一张适合列表的封面
function pickGameImage(images: KeyImage[] | undefined): string {
  if (!images) {
    return '';
  }
  for (let i = 0; i < IMG_PREF.length; i++) {
    const pref = IMG_PREF[i];
    for (let j = 0; j < images.length; j++) {
      const u = images[j].url;
      if (u && images[j].type === pref) {
        return u;
      }
    }
  }
  // 没有命中优先类型则退回第一张有地址的图
  for (let j = 0; j < images.length; j++) {
    const u = images[j].url;
    if (u) {
      return u;
    }
  }
  return '';
}

// 拼出官方商店领取/详情页地址（登录后点“获取”即入库）
function claimUrlOf(el: ElementItem): string {
  const ns = el.catalogNs;
  if (ns && ns.mappings) {
    for (let i = 0; i < ns.mappings.length; i++) {
      const mp = ns.mappings[i];
      const slug = mp.pageSlug;
      if (slug && mp.pageType === 'productHome') {
        return 'https://store.epicgames.com/p/' + slug;
      }
    }
  }
  // 部分条目（如冬促神秘游戏）不再带 catalogNs 产品页映射，退回条目自带的商品 slug 拼商店页；
  // 未揭晓的神秘游戏 productSlug 是占位符 "[]"，此时再用 urlSlug 兜底
  const ps: string | null | undefined = el.productSlug;
  if (ps && ps.length > 0 && ps !== '[]') {
    return 'https://store.epicgames.com/p/' + ps;
  }
  const us: string | undefined = el.urlSlug;
  if (us && us.length > 0) {
    return 'https://store.epicgames.com/p/' + us;
  }
  return CLAIM_FALLBACK;
}

// 毫秒时间格式化为本地时间 "M-d HH:mm"
function fmtMdHm(ms: number): string {
  if (!isFinite(ms)) {
    return '';
  }
  const d = new Date(ms);
  return (d.getMonth() + 1) + '-' + pad2(d.getDate()) + ' ' +
    pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}

// 从 price.totalPrice 取原价（单位：分）；缺失/非法/≤0 返回 0
function originalPriceOf(el: ElementItem): number {
  const p = el.price;
  const t = p ? p.totalPrice : undefined;
  const v = t ? t.originalPrice : undefined;
  if (typeof v === 'number' && isFinite(v) && v > 0) {
    return Math.round(v);
  }
  return 0;
}

// ================= 纯展示/筛选辅助函数（可被单元测试直接覆盖） =================

// 剩余时长格式化：如 "2天3小时" / "3小时20分" / "15分钟" / "不到1分钟"；≤0 或非法返回空串
export function fmtDuration(msLeft: number): string {
  if (!isFinite(msLeft) || msLeft <= 0) {
    return '';
  }
  const mins: number = Math.floor(msLeft / 60000);
  if (mins < 1) {
    return '不到1分钟';
  }
  if (mins < 60) {
    return mins + '分钟';
  }
  const hours: number = Math.floor(mins / 60);
  const remMin: number = mins % 60;
  if (hours < 24) {
    return remMin > 0 ? hours + '小时' + remMin + '分' : hours + '小时';
  }
  const days: number = Math.floor(hours / 24);
  const remHours: number = hours % 24;
  return remHours > 0 ? days + '天' + remHours + '小时' : days + '天';
}

// 金额格式化（入参为“分”，如 1999 → "$19.99"）；≤0 或非法返回空串
export function fmtUsd(cents: number): string {
  if (!isFinite(cents) || cents <= 0) {
    return '';
  }
  const c: number = Math.round(cents);
  return '$' + Math.floor(c / 100) + '.' + pad2(c % 100);
}

// 标题归一化：账号同步/历史/接口三处来源写法常有差异
// （如「Down in Bermuda（逃出百慕大）」vs「Down in Bermuda」、全/半角括号、大小写与标点），
// 统一去掉括号补充说明与非字母数字字符后再比对，避免“明明已入库却匹配不上”。
export function normTitle(s: string): string {
  let t: string = s.toLowerCase();
  t = t.replace(/[（(][^）)]*[）)]/g, '');
  t = t.replace(/[^a-z0-9\u4e00-\u9fa5]/g, '');
  return t;
}

// 历史状态筛选取值：全部 / 已领取 / 未领取
export const HIST_FILTER_ALL: string = 'all';
export const HIST_FILTER_CLAIMED: string = 'claimed';
export const HIST_FILTER_UNCLAIMED: string = 'unclaimed';

// 历史条目是否命中筛选：query=标题关键词（忽略大小写，空=不限），
// status=all/claimed/unclaimed，year=开领年份（0=全部年份），claimed=该游戏当前是否已入库
export function histMatch(title: string, startMs: number, claimed: boolean, query: string,
  status: string, year: number): boolean {
  if (year > 0 && new Date(startMs).getFullYear() !== year) {
    return false;
  }
  if (status === HIST_FILTER_CLAIMED && !claimed) {
    return false;
  }
  if (status === HIST_FILTER_UNCLAIMED && claimed) {
    return false;
  }
  const q: string = query.trim().toLowerCase();
  if (q.length > 0 && title.toLowerCase().indexOf(q) < 0) {
    return false;
  }
  return true;
}

// “EPIC 免费周”期次键：以最近一个周四（含当天）的日期作为这一周的标识。
// EPIC 每周四更新免费档期；每周更新提醒按该键去重，同一期只提醒一次。
export function weeklyEditionKey(ms: number): string {
  const d: Date = new Date(ms);
  // 周日=0、周一=1 … 周四=4：回退到最近一个周四
  const back: number = (d.getDay() - 4 + 7) % 7;
  const t: Date = new Date(d.getFullYear(), d.getMonth(), d.getDate());
  t.setDate(t.getDate() - back);
  return t.getFullYear() + '-' + (t.getMonth() + 1) + '-' + t.getDate();
}

// 临期提醒窗口：免费结束前 24 小时内仍未领取则提醒
export const ENDING_WINDOW_MS: number = 24 * 3600 * 1000;

// 临期去重键：标题 + 截止时刻（同一期只提醒一次）
export function endingKeyOf(title: string, endMs: number): string {
  return title + '|' + endMs;
}

// 当前列表中“将在 ENDING_WINDOW_MS 内结束免费”的全部条目去重键（供调用方持久化）
export function endingKeys(nowArr: GameItem[], nowMs: number): string[] {
  const out: string[] = [];
  for (let i = 0; i < nowArr.length; i++) {
    const it: GameItem = nowArr[i];
    const end: number = typeof it.endMs === 'number' ? it.endMs : 0;
    const left: number = end - nowMs;
    if (end > 0 && left > 0 && left <= ENDING_WINDOW_MS) {
      out.push(endingKeyOf(it.title, end));
    }
  }
  return out;
}

// 需要在后台提醒“快结束还没领”的标题：临期内 && 未入库（归一化比对） && 本期未提醒过
export function endingSoonTitles(nowArr: GameItem[], ownedNorm: Set<string>, doneKeys: string[],
  nowMs: number): string[] {
  const out: string[] = [];
  for (let i = 0; i < nowArr.length; i++) {
    const it: GameItem = nowArr[i];
    const end: number = typeof it.endMs === 'number' ? it.endMs : 0;
    const left: number = end - nowMs;
    if (!(end > 0 && left > 0 && left <= ENDING_WINDOW_MS)) {
      continue;
    }
    const n: string = normTitle(it.title);
    if (n.length > 0 && ownedNorm.has(n)) {
      continue;
    }
    if (doneKeys.indexOf(endingKeyOf(it.title, end)) >= 0) {
      continue;
    }
    if (out.indexOf(it.title) < 0) {
      out.push(it.title);
    }
  }
  return out;
}

// 从一组促销档位里挑选折扣 100% 的那一档
// wantNow=true 选“正在进行”，false 选“即将开始（最早的）”
function pickFree(groups: PromoGroup[] | undefined, now: number, wantNow: boolean): PromoOffer | null {
  if (!groups) {
    return null;
  }
  let best: PromoOffer | null = null;
  for (const g of groups) {
    const list = g.promotionalOffers;
    if (!list) {
      continue;
    }
    for (const offer of list) {
      const setting = offer.discountSetting;
      if (!setting || setting.discountPercentage !== 0) {
        continue;
      }
      const start: number = Date.parse(offer.startDate);
      const end: number = Date.parse(offer.endDate);
      if (wantNow) {
        // 正在进行的免费领取，选最早结束的
        if (start <= now && end > now) {
          if (best === null || end < Date.parse(best.endDate)) {
            best = offer;
          }
        }
      } else if (start > now) {
        // 即将开始的免费领取，选最早开始的
        if (best === null || start < Date.parse(best.startDate)) {
          best = offer;
        }
      }
    }
  }
  return best;
}

// 解析诊断文案：把 FreeLists 里的诊断计数拼成一行，供运行日志记录
export function parseDiagText(lists: FreeLists): string {
  let s: string = '接口条目 ' + lists.total + ' 条：计入 ' + lists.picked + ' 条，非游戏/未识别 ' +
    lists.nonGame + ' 条';
  if (lists.skippedTypes.length > 0) {
    s += '（' + lists.skippedTypes + '）';
  }
  s += '，无促销 ' + lists.noPromo + ' 条，本期无免费档期 ' + lists.noFreeOffer + ' 条';
  return s;
}

// 解析接口文本，分类出“现在免费”与“即将免费”
// 返回 null 表示数据格式异常（页面应显示失败；后台任务应静默跳过本次）
export function parseFree(text: string): FreeLists | null {
  try {
    const resp: EpicResponse = JSON.parse(text) as EpicResponse;
    const data = resp.data;
    const catalog = data ? data.Catalog : undefined;
    const store = catalog ? catalog.searchStore : undefined;
    const elements = store ? store.elements : undefined;
    if (!elements) {
      return null;
    }

    const nowMs: number = Date.now();
    const total: number = elements.length;
    let picked: number = 0;
    let noPromo: number = 0;
    let nonGame: number = 0;
    let noFreeOffer: number = 0;
    // 被过滤条目的 offerType 计数：接口新增类型时，日志里能直接看到它的分布
    const skipped: Map<string, number> = new Map<string, number>();
    const bumpSkip = (type: string): void => {
      const key: string = type.length > 0 ? type : '(无 offerType)';
      const old: number | undefined = skipped.get(key);
      skipped.set(key, old === undefined ? 1 : old + 1);
    };
    const nowArr: GameItem[] = [];
    const soonArr: GameItem[] = [];
    for (const el of elements) {
      if (!el.title) {
        nonGame++;
        bumpSkip('(无标题)');
        continue;
      }
      if (!isGameType(el)) {
        nonGame++;
        bumpSkip(el.offerType ? el.offerType : '');
        continue;
      }
      const promo = el.promotions;
      if (!promo) {
        noPromo++;
        continue;
      }
      // 正在免费领取
      const cur = pickFree(promo.promotionalOffers, nowMs, true);
      if (cur) {
        if (nowArr.length < MAX_NOW) {
          // 档期起点用促销真实 startDate：一款游戏连续免费多天时，
          // 若按“检测时刻”当 startMs，跨天检测会生成不同的“标题|日期”去重键，
          // 导致同一期被当成多期重复写入历史；用真实开领日则整期恒定。
          const curStart: number = Date.parse(cur.startDate);
          const item: GameItem = {
            title: el.title,
            sub: '免费至 ' + fmtMdHm(Date.parse(cur.endDate)),
            img: pickGameImage(el.keyImages),
            claim: claimUrlOf(el),
            startMs: curStart > 0 ? curStart : nowMs,
            endMs: Date.parse(cur.endDate)
          };
          const price: number = originalPriceOf(el);
          if (price > 0) {
            item.originalPrice = price;
          }
          nowArr.push(item);
          picked++;
        }
        continue;
      }
      // 即将开始免费领取
      const up = pickFree(promo.upcomingPromotionalOffers, nowMs, false);
      if (up) {
        if (soonArr.length < MAX_SOON) {
          const start: number = Date.parse(up.startDate);
          const item: GameItem = {
            title: el.title,
            sub: fmtMdHm(start) + ' 起免费',
            img: pickGameImage(el.keyImages),
            claim: '',
            startMs: start
          };
          const price: number = originalPriceOf(el);
          if (price > 0) {
            item.originalPrice = price;
          }
          soonArr.push(item);
          picked++;
        }
        continue;
      }
      // 是游戏、也有促销信息，但当前/即将都没有 100% 折扣档期（如仍在打折售卖）
      noFreeOffer++;
    }
    soonArr.sort((a: GameItem, b: GameItem): number => a.startMs - b.startMs);
    let skippedTypes: string = '';
    skipped.forEach((count: number, type: string) => {
      skippedTypes += (skippedTypes.length > 0 ? '、' : '') + type + '×' + count;
    });
    const lists: FreeLists = {
      nowArr: nowArr,
      soonArr: soonArr,
      total: total,
      picked: picked,
      noPromo: noPromo,
      nonGame: nonGame,
      noFreeOffer: noFreeOffer,
      skippedTypes: skippedTypes
    };
    return lists;
  } catch (e) {
    return null;
  }
}
