// FreeParse.test.ets —— FreeParse（EPIC 免费促销接口纯解析）的本地单元测试。
// 覆盖：正常 BASE_GAME 条目、冬促神秘游戏 offerType=OTHERS、非游戏过滤、折扣非 100% 过滤、
// 领取页 slug 回退链、封面优先级、诊断计数与畸形响应。

import { describe, it, expect } from '@ohos/hypium';
import {
  parseFree,
  parseDiagText,
  FreeLists,
  GameItem,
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
} from '../main/ets/common/FreeParse';

// ---- 与接口返回结构一致的测试夹具类型 ----
interface TDiscount {
  discountPercentage: number;
}

interface TOffer {
  startDate: string;
  endDate: string;
  discountSetting: TDiscount;
}

interface TGroup {
  promotionalOffers: TOffer[];
}

interface TPromos {
  promotionalOffers?: TGroup[];
  upcomingPromotionalOffers?: TGroup[];
}

interface TImage {
  type: string;
  url: string;
}

interface TMapping {
  pageSlug: string;
  pageType: string;
}

interface TCatalogNs {
  mappings: TMapping[];
}

interface TCategory {
  path: string;
}

interface TTotalPrice {
  originalPrice?: number;
  discountPrice?: number;
  currencyCode?: string;
}

interface TPrice {
  totalPrice?: TTotalPrice;
}

interface TEl {
  title?: string;
  offerType?: string;
  promotions?: TPromos;
  keyImages?: TImage[];
  catalogNs?: TCatalogNs;
  categories?: TCategory[];
  productSlug?: string | null;
  urlSlug?: string;
  price?: TPrice;
}

interface TStore {
  elements: TEl[];
}

interface TCatalog {
  searchStore: TStore;
}

interface TData {
  Catalog: TCatalog;
}

interface TPayload {
  data: TData;
}

const HOUR: number = 3600 * 1000;
const DAY: number = 24 * HOUR;

function offer(startMs: number, endMs: number, pct: number = 0): TOffer {
  return {
    startDate: new Date(startMs).toISOString(),
    endDate: new Date(endMs).toISOString(),
    discountSetting: { discountPercentage: pct }
  };
}

// 正在进行的 100% 免费档
function nowPromo(now: number): TPromos {
  return { promotionalOffers: [{ promotionalOffers: [offer(now - HOUR, now + HOUR)] }] };
}

// 即将开始的 100% 免费档
function soonPromo(now: number, startOffset: number): TPromos {
  return { upcomingPromotionalOffers: [{ promotionalOffers: [offer(now + startOffset, now + startOffset + DAY)] }] };
}

function payload(elements: TEl[]): string {
  const p: TPayload = { data: { Catalog: { searchStore: { elements: elements } } } };
  return JSON.stringify(p);
}

function gameNow(now: number, title: string, type: string = 'BASE_GAME'): TEl {
  return {
    title: title,
    offerType: type,
    promotions: nowPromo(now),
    keyImages: [
      { type: 'OfferImageTall', url: 'https://img/tall.jpg' },
      { type: 'DieselStoreFrontWide', url: 'https://img/wide.jpg' }
    ],
    catalogNs: { mappings: [{ pageSlug: 'slug-' + title, pageType: 'productHome' }] }
  };
}

function has(list: string[], sub: string): boolean {
  for (let i = 0; i < list.length; i++) {
    if (list[i].indexOf(sub) >= 0) {
      return true;
    }
  }
  return false;
}

export default function freeParseTest() {
  describe('FreeParse', () => {
    it('parses_now_and_soon', 0, () => {
      const now: number = Date.now();
      const els: TEl[] = [
        gameNow(now, 'Now Game'),
        {
          title: 'Soon Game',
          offerType: 'EDITION',
          promotions: soonPromo(now, DAY),
          keyImages: [{ type: 'Thumbnail', url: 'https://img/thumb.jpg' }],
          catalogNs: { mappings: [] }
        }
      ];
      const lists: FreeLists | null = parseFree(payload(els));
      expect(lists === null).assertFalse();
      const l: FreeLists = lists as FreeLists;
      expect(l.nowArr.length).assertEqual(1);
      expect(l.nowArr[0].title).assertEqual('Now Game');
      expect(l.nowArr[0].claim).assertEqual('https://store.epicgames.com/p/slug-Now Game');
      expect(l.nowArr[0].img).assertEqual('https://img/wide.jpg');
      expect(l.nowArr[0].sub.indexOf('免费至 ') === 0).assertTrue();
      expect(l.nowArr[0].startMs).assertEqual(Date.parse(offer(now - HOUR, now + HOUR).startDate));
      expect(l.nowArr[0].endMs === undefined).assertFalse();
      expect(l.soonArr.length).assertEqual(1);
      expect(l.soonArr[0].title).assertEqual('Soon Game');
      expect(l.soonArr[0].claim).assertEqual('');
      expect(l.soonArr[0].sub.indexOf(' 起免费') > 0).assertTrue();
      expect(l.total).assertEqual(2);
      expect(l.picked).assertEqual(2);
      expect(l.nonGame).assertEqual(0);
      expect(l.noPromo).assertEqual(0);
      expect(l.noFreeOffer).assertEqual(0);
    });

    it('accepts_others_mystery_game_with_games_category', 0, () => {
      // 回归用例：2026 冬促神秘游戏的 offerType 为 OTHERS，categories 含 games；
      // 旧规则只认 BASE_GAME/EDITION/BUNDLE 会把整批条目过滤掉导致列表为空。
      const now: number = Date.now();
      const el: TEl = {
        title: 'UNBEATABLE',
        offerType: 'OTHERS',
        promotions: nowPromo(now),
        keyImages: [{ type: 'OfferImageTall', url: 'https://img/unbeatable.jpg' }],
        categories: [{ path: 'freegames/vaulted' }, { path: 'freegames' }, { path: 'games' }, { path: 'applications' }],
        catalogNs: { mappings: [] },
        productSlug: 'unbeatable-e0ea49',
        urlSlug: 'holidaysale-mysterygame11-2026'
      };
      const lists: FreeLists | null = parseFree(payload([el]));
      expect(lists === null).assertFalse();
      const l: FreeLists = lists as FreeLists;
      expect(l.nowArr.length).assertEqual(1);
      expect(l.nowArr[0].title).assertEqual('UNBEATABLE');
      // productSlug 优先于 urlSlug
      expect(l.nowArr[0].claim).assertEqual('https://store.epicgames.com/p/unbeatable-e0ea49');
      expect(l.picked).assertEqual(1);
      expect(l.nonGame).assertEqual(0);
    });

    it('filters_others_non_game_and_counts_types', 0, () => {
      const now: number = Date.now();
      const dlc: TEl = {
        title: 'Some Skin Pack',
        offerType: 'OTHERS',
        promotions: nowPromo(now),
        categories: [{ path: 'addons' }]
      };
      const lists: FreeLists | null = parseFree(payload([dlc]));
      const l: FreeLists = lists as FreeLists;
      expect(l.nowArr.length).assertEqual(0);
      expect(l.total).assertEqual(1);
      expect(l.picked).assertEqual(0);
      expect(l.nonGame).assertEqual(1);
      expect(l.skippedTypes).assertEqual('OTHERS×1');
    });

    it('collects_diagnostics_for_mixed_payload', 0, () => {
      const now: number = Date.now();
      const els: TEl[] = [
        gameNow(now, 'OK Game')
      ];
      // 未知 offerType
      const weird: TEl = { title: 'Weird', offerType: 'WEIRD', promotions: nowPromo(now) };
      els.push(weird);
      // 非游戏 OTHERS
      const dlc: TEl = {
        title: 'DLC', offerType: 'OTHERS', promotions: nowPromo(now), categories: [{ path: 'addons' }]
      };
      els.push(dlc);
      // 游戏但无促销信息
      const noPromoEl: TEl = { title: 'No Promo', offerType: 'BASE_GAME' };
      els.push(noPromoEl);
      // 游戏有促销但折扣不是 100%
      const half: TEl = {
        title: 'Half Price',
        offerType: 'BASE_GAME',
        promotions: { promotionalOffers: [{ promotionalOffers: [offer(now - HOUR, now + HOUR, 50)] }] }
      };
      els.push(half);
      // 无标题条目
      const noTitle: TEl = { offerType: 'BASE_GAME', promotions: nowPromo(now) };
      els.push(noTitle);

      const l: FreeLists = parseFree(payload(els)) as FreeLists;
      expect(l.nowArr.length).assertEqual(1);
      expect(l.nowArr[0].title).assertEqual('OK Game');
      expect(l.total).assertEqual(6);
      expect(l.picked).assertEqual(1);
      expect(l.nonGame).assertEqual(3);
      expect(l.noPromo).assertEqual(1);
      expect(l.noFreeOffer).assertEqual(1);
      const types: string[] = l.skippedTypes.split('、');
      expect(has(types, 'WEIRD×1')).assertTrue();
      expect(has(types, 'OTHERS×1')).assertTrue();
      expect(has(types, '(无标题)×1')).assertTrue();
      const diag: string = parseDiagText(l);
      expect(diag.indexOf('接口条目 6 条') === 0).assertTrue();
      expect(diag.indexOf('非游戏/未识别 3 条') > 0).assertTrue();
      expect(diag.indexOf('本期无免费档期 1 条') > 0).assertTrue();
    });

    it('claim_url_fallbacks', 0, () => {
      const now: number = Date.now();
      // productSlug 为占位符 "[]" 时退回 urlSlug
      const placeholder: TEl = {
        title: 'Mystery 12',
        offerType: 'OTHERS',
        promotions: nowPromo(now),
        categories: [{ path: 'games' }],
        catalogNs: { mappings: [] },
        productSlug: '[]',
        urlSlug: 'holidaysale-mysterygame12-2026'
      };
      // 两种 slug 都没有时退回免费专区页
      const bare: TEl = {
        title: 'Bare Game',
        offerType: 'BASE_GAME',
        promotions: nowPromo(now)
      };
      const l: FreeLists = parseFree(payload([placeholder, bare])) as FreeLists;
      const byTitle: Map<string, GameItem> = new Map<string, GameItem>();
      for (const it of l.nowArr) {
        byTitle.set(it.title, it);
      }
      expect((byTitle.get('Mystery 12') as GameItem).claim)
        .assertEqual('https://store.epicgames.com/p/holidaysale-mysterygame12-2026');
      expect((byTitle.get('Bare Game') as GameItem).claim).assertEqual('https://store.epicgames.com/free-games');
    });

    it('picks_image_by_preference_and_fallback', 0, () => {
      const now: number = Date.now();
      // 只有低优先级图时命中 OfferImageTall
      const low: TEl = {
        title: 'Low Prio',
        offerType: 'BASE_GAME',
        promotions: nowPromo(now),
        keyImages: [{ type: 'Thumbnail', url: 'https://img/thumb.jpg' }, { type: 'OfferImageTall', url: 'https://img/tall.jpg' }]
      };
      // 没有命中优先类型时退回第一张有地址的图
      const odd: TEl = {
        title: 'Odd Type',
        offerType: 'BASE_GAME',
        promotions: nowPromo(now),
        keyImages: [{ type: 'SomeNewType', url: 'https://img/new.jpg' }]
      };
      // 无图片
      const noImg: TEl = { title: 'No Img', offerType: 'BASE_GAME', promotions: nowPromo(now) };
      const l: FreeLists = parseFree(payload([low, odd, noImg])) as FreeLists;
      const byTitle: Map<string, GameItem> = new Map<string, GameItem>();
      for (const it of l.nowArr) {
        byTitle.set(it.title, it);
      }
      expect((byTitle.get('Low Prio') as GameItem).img).assertEqual('https://img/tall.jpg');
      expect((byTitle.get('Odd Type') as GameItem).img).assertEqual('https://img/new.jpg');
      expect((byTitle.get('No Img') as GameItem).img).assertEqual('');
    });

    it('sorts_upcoming_by_start_time', 0, () => {
      const now: number = Date.now();
      const later: TEl = { title: 'Later', offerType: 'BASE_GAME', promotions: soonPromo(now, 3 * DAY) };
      const earlier: TEl = { title: 'Earlier', offerType: 'BASE_GAME', promotions: soonPromo(now, DAY) };
      const l: FreeLists = parseFree(payload([later, earlier])) as FreeLists;
      expect(l.soonArr.length).assertEqual(2);
      expect(l.soonArr[0].title).assertEqual('Earlier');
      expect(l.soonArr[1].title).assertEqual('Later');
      expect(l.nowArr.length).assertEqual(0);
    });

    it('caps_now_list_and_ignores_expired', 0, () => {
      const now: number = Date.now();
      const els: TEl[] = [];
      for (let i = 0; i < 4; i++) {
        els.push(gameNow(now, 'G' + i));
      }
      // 已过期的免费档不计入“现在免费”
      const expired: TEl = {
        title: 'Expired',
        offerType: 'BASE_GAME',
        promotions: { promotionalOffers: [{ promotionalOffers: [offer(now - 2 * DAY, now - HOUR)] }] }
      };
      els.push(expired);
      const l: FreeLists = parseFree(payload(els)) as FreeLists;
      expect(l.nowArr.length).assertEqual(3);
      for (const it of l.nowArr) {
        expect(it.title === 'Expired').assertFalse();
      }
      expect(l.noFreeOffer).assertEqual(1);
    });

    it('handles_empty_and_malformed_payloads', 0, () => {
      const empty: FreeLists = parseFree(payload([])) as FreeLists;
      expect(empty.nowArr.length).assertEqual(0);
      expect(empty.soonArr.length).assertEqual(0);
      expect(empty.total).assertEqual(0);
      expect(empty.picked).assertEqual(0);
      expect(parseFree('not json') === null).assertTrue();
      expect(parseFree('{}') === null).assertTrue();
      expect(parseFree('{"data":{}}') === null).assertTrue();
      expect(parseFree('{"data":{"Catalog":{}}}') === null).assertTrue();
      expect(parseFree('{"data":{"Catalog":{"searchStore":{"elements":[]}}}}') === null).assertFalse();
    });

    it('captures_original_price', 0, () => {
      const now: number = Date.now();
      const priced: TEl = gameNow(now, 'Priced Game');
      priced.price = { totalPrice: { originalPrice: 1999, discountPrice: 0, currencyCode: 'USD' } };
      const noPrice: TEl = gameNow(now, 'No Price');
      const zeroPrice: TEl = gameNow(now, 'Zero Price');
      zeroPrice.price = { totalPrice: { originalPrice: 0 } };
      const l: FreeLists = parseFree(payload([priced, noPrice, zeroPrice])) as FreeLists;
      const byTitle: Map<string, GameItem> = new Map<string, GameItem>();
      for (const it of l.nowArr) {
        byTitle.set(it.title, it);
      }
      expect((byTitle.get('Priced Game') as GameItem).originalPrice).assertEqual(1999);
      expect((byTitle.get('No Price') as GameItem).originalPrice === undefined).assertTrue();
      expect((byTitle.get('Zero Price') as GameItem).originalPrice === undefined).assertTrue();
    });

    it('formats_duration_and_usd', 0, () => {
      expect(fmtDuration(0)).assertEqual('');
      expect(fmtDuration(-1000)).assertEqual('');
      expect(fmtDuration(30000)).assertEqual('不到1分钟');
      expect(fmtDuration(15 * 60000)).assertEqual('15分钟');
      expect(fmtDuration(2 * 3600000)).assertEqual('2小时');
      expect(fmtDuration(2 * 3600000 + 20 * 60000)).assertEqual('2小时20分');
      expect(fmtDuration(2 * DAY)).assertEqual('2天');
      expect(fmtDuration(2 * DAY + 3 * 3600000)).assertEqual('2天3小时');
      expect(fmtUsd(0)).assertEqual('');
      expect(fmtUsd(-5)).assertEqual('');
      expect(fmtUsd(100)).assertEqual('$1.00');
      expect(fmtUsd(1999)).assertEqual('$19.99');
      expect(fmtUsd(12345)).assertEqual('$123.45');
    });

    it('normalizes_titles', 0, () => {
      expect(normTitle('Down in Bermuda（逃出百慕大）')).assertEqual('downinbermuda');
      expect(normTitle('Down in Bermuda')).assertEqual('downinbermuda');
      expect(normTitle('The Hunter: Call of the Wild™')).assertEqual('thehuntercallofthewild');
      expect(normTitle('  《Foretales》 ')).assertEqual('foretales');
      expect(normTitle('')).assertEqual('');
    });

    it('filters_history_items', 0, () => {
      const t: string = 'Grand Theft Auto V';
      const start: number = new Date(2024, 4, 16).getTime();
      // 关键词忽略大小写
      expect(histMatch(t, start, false, 'theft', HIST_FILTER_ALL, 0)).assertTrue();
      expect(histMatch(t, start, false, 'THEFT', HIST_FILTER_ALL, 0)).assertTrue();
      expect(histMatch(t, start, false, 'minecraft', HIST_FILTER_ALL, 0)).assertFalse();
      // 状态筛选
      expect(histMatch(t, start, true, '', HIST_FILTER_CLAIMED, 0)).assertTrue();
      expect(histMatch(t, start, false, '', HIST_FILTER_CLAIMED, 0)).assertFalse();
      expect(histMatch(t, start, false, '', HIST_FILTER_UNCLAIMED, 0)).assertTrue();
      expect(histMatch(t, start, true, '', HIST_FILTER_UNCLAIMED, 0)).assertFalse();
      // 年份筛选
      expect(histMatch(t, start, false, '', HIST_FILTER_ALL, 2024)).assertTrue();
      expect(histMatch(t, start, false, '', HIST_FILTER_ALL, 2025)).assertFalse();
      expect(histMatch(t, start, false, '', HIST_FILTER_ALL, 0)).assertTrue();
      // 组合条件
      expect(histMatch(t, start, false, 'auto', HIST_FILTER_CLAIMED, 2024)).assertFalse();
      expect(histMatch(t, start, true, 'auto', HIST_FILTER_CLAIMED, 2024)).assertTrue();
    });

    it('finds_ending_soon_unclaimed', 0, () => {
      const now: number = Date.now();
      const mk = (title: string, endMs: number): GameItem => {
        const it: GameItem = { title: title, sub: '', img: '', claim: 'https://x', startMs: now - DAY, endMs: endMs };
        return it;
      };
      const arr: GameItem[] = [
        mk('Ends In 12h', now + 12 * HOUR),
        mk('Ends In 30h', now + 30 * HOUR),
        mk('Already Claimed', now + 10 * HOUR),
        mk('Ended', now - HOUR)
      ];
      const owned: Set<string> = new Set<string>();
      owned.add(normTitle('already claimed!'));
      const keys: string[] = endingKeys(arr, now);
      expect(keys.length).assertEqual(2);
      const first: string[] = endingSoonTitles(arr, owned, [], now);
      expect(first.length).assertEqual(1);
      expect(first[0]).assertEqual('Ends In 12h');
      // 已提醒过的本期不再提醒
      const done: string[] = [endingKeyOf('Ends In 12h', now + 12 * HOUR)];
      expect(endingSoonTitles(arr, owned, done, now).length).assertEqual(0);
    });

    it('groups_weekly_edition_by_thursday', 0, () => {
      // 2026-12-31 为周四；周日/周一/周三都归属同一个周四期次
      expect(weeklyEditionKey(new Date(2026, 11, 31, 12, 0).getTime())).assertEqual('2026-12-31');
      expect(weeklyEditionKey(new Date(2026, 11, 27, 23, 30).getTime())).assertEqual('2026-12-24');
      expect(weeklyEditionKey(new Date(2026, 11, 28, 8, 0).getTime())).assertEqual('2026-12-24');
      expect(weeklyEditionKey(new Date(2026, 11, 30, 8, 0).getTime())).assertEqual('2026-12-24');
      expect(weeklyEditionKey(new Date(2027, 0, 1, 0, 30).getTime())).assertEqual('2026-12-31');
    });
  });
}
