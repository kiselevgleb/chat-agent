export interface Http {
  get(url: string): Promise<string>;
  post(url: string, form: Record<string, string>): Promise<string>;
}

export interface Parsed {
  branches: { key: string; name: string; address: string; phone: string | null; hours: string | null }[];
  services: {
    branchKey: string; category: string; name: string; price: number;
    isFrom: boolean; priceText: string; specialty: string | null;
  }[];
  doctors: {
    key: string; fullName: string; specialties: string[]; branchKey: string | null;
    bio: string | null; bookingOpen: boolean | null;
  }[];
  biosComplete: boolean;                       // all doctor bios were downloaded
  articles: { source: string; title: string; content: string }[];
  promotions: { key: string; title: string }[];
}

export type Kind = 'branches' | 'doctors' | 'services' | 'articles';

export interface SiteAdapter {
  name: string;
  minimum: Record<Kind, number>;               // a run below this is rejected
  collect(http: Http): Promise<Parsed>;
}
