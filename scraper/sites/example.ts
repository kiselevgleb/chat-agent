// Example adapter: a fictional clinic with a Russian-language website.
// Used in tests (scraper/fixtures/example); there is no real website at this address.
import { load } from 'cheerio';
import type { SiteAdapter, Http, Parsed } from '../src/types.js';
import { clean, parsePrice, fillMissingCategories } from '../src/normalize.js';

export const EXAMPLE_BASE = 'https://clinic.example';

const BRANCHES = [
  { key: 'north', tab: 'Улыбка на Северной', name: 'Улыбка на Северной', address: 'г. Примерск, ул. Северная, 1' },
  { key: 'park', tab: 'Улыбка у парка', name: 'Улыбка у парка', address: 'г. Примерск, Парковая аллея, 7' },
];
const CLINICAL_SECTIONS = ['Гигиена', 'Терапия'];
const CATEGORY_SPECIALTY: [RegExp, string][] = [[/ГИГИЕН/, 'Гигиена'], [/ТЕРАПИ/, 'Терапия']];

const example: SiteAdapter = {
  name: 'example',
  minimum: { branches: 2, doctors: 1, services: 2, articles: 1 },

  async collect(http: Http): Promise<Parsed> {
    const $p = load(await http.get(`${EXAMPLE_BASE}/price/`));
    const tabs = $p('ul.switcher-tab li').map((_, li) => clean($p(li).text())).get();
    const services: Parsed['services'] = [];
    $p('div.switcher-wrap').each((i, wrap) => {
      const branch = BRANCHES.find(b => b.tab === tabs[i]);
      if (!branch) throw new Error(`Unknown branch tab: "${tabs[i]}"`);
      let category = '';
      $p(wrap).find('h2, table').each((_, el) => {
        if (el.tagName === 'h2') { category = clean($p(el).text()); return; }
        $p(el).find('tr').each((_, tr) => {
          const cells = $p(tr).find('td').map((_, td) => clean($p(td).text())).get();
          const price = cells.length === 2 ? parsePrice(cells[1]) : null;
          if (price) services.push({
            branchKey: branch.key, category, name: cells[0], ...price,
            specialty: CATEGORY_SPECIALTY.find(([re]) => re.test(category))?.[1] ?? null,
          });
        });
        category = '';   // a table without its own heading does not inherit the previous one
      });
    });
    fillMissingCategories(services, BRANCHES[0].key, CATEGORY_SPECIALTY);

    const articles: Parsed['articles'] = [];
    $p('.faq-element').each((_, el) => {
      articles.push({
        source: `${EXAMPLE_BASE}/price/`,
        title: clean($p(el).find('.question').text()),
        content: clean($p(el).find('.quest-text').text()),
      });
    });

    // Here the doctor bio is in the data-bio attribute (a real website may load it separately)
    const $s = load(await http.get(`${EXAMPLE_BASE}/specialists/`));
    const doctors = new Map<string, Parsed['doctors'][number]>();
    $s('h2').each((_, h2) => {
      const section = clean($s(h2).text());
      if (!CLINICAL_SECTIONS.includes(section)) return;
      $s(h2).closest('[id^="block"]').find('a.btn-modal-open[data-detail="tariff"]').each((_, a) => {
        const key = $s(a).attr('data-element-id');
        if (!key) return;
        const d = doctors.get(key) ?? {
          key, specialties: [], branchKey: null, bookingOpen: true,
          fullName: clean($s(a).closest('.element').find('.empl-name').text()),
          bio: clean($s(a).attr('data-bio') ?? '') || null,
        };
        if (!d.specialties.includes(section)) d.specialties.push(section);
        doctors.set(key, d);
      });
    });

    return {
      branches: BRANCHES.map(b => ({ key: b.key, name: b.name, address: b.address,
                                     phone: null, hours: 'ежедневно с 10:00 до 19:00' })),
      services, doctors: [...doctors.values()], biosComplete: true, articles, promotions: [],
    };
  },
};

export default example;
