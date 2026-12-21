-- Fictional phones, bios, promotion and FAQ. Not for a database with real data.
SET search_path = clinic, public;

UPDATE branches SET phone = '+1 (212) 555-0101' WHERE source_key = 'north';
UPDATE branches SET phone = '+1 (212) 555-0102' WHERE source_key = 'park';
UPDATE services s SET category = sp.name FROM specialties sp WHERE sp.id = s.specialty_id;

UPDATE doctors d SET bio = v.bio, booking_open = true
FROM (VALUES
  ('d1', '8 years of experience. Professional cleaning and fillings.'),
  ('d2', '12 years of experience. Fillings and root canal treatment.'),
  ('d3', '15 years of experience. Extractions and implants.'),
  ('d4', '10 years of experience. Crowns, veneers and dentures.'),
  ('d5', '9 years of experience. Braces and aligners.')) v(k, bio)
WHERE d.source_key = v.k;

INSERT INTO promotions (source_key, title) VALUES
  ('/promo/first-visit', 'Free check-up when treatment starts the same day');

INSERT INTO knowledge_chunks (source, chunk_no, title, content, content_hash)
SELECT 'https://clinic.example/faq', v.n, v.title, v.content, md5(v.title || v.content)
FROM (VALUES
  (0, 'Does getting an implant hurt?', 'Implants are placed under local anaesthesia, so the procedure itself is usually painless. Some pain and swelling is possible for a few days afterwards; the dentist will advise how to relieve it.'),
  (1, 'Can I get an implant right after an extraction?', 'Sometimes, if there is enough bone and no inflammation. The dentist decides after an examination and an X-ray.'),
  (2, 'How often do I need a professional cleaning?', 'Usually every six months. With braces or gum disease the dentist may recommend it more often.'),
  (3, 'Does a tooth extraction hurt?', 'Extractions are done under anaesthesia. The area may be sore for a few days. If the pain gets worse or you have a fever, contact your dentist.'),
  (4, 'How long do I need to wear braces?', 'Usually one to two years. The orthodontist gives the exact time after diagnostics.')
) v(n, title, content);
