-- Fictional demo clinic. Not for a database with real data.
SET search_path = clinic, public;
INSERT INTO branches (source_key, name, address, hours) VALUES
 ('north','Smile on North Street','1 North Street, Sampleville','daily 10:00–19:00'),
 ('park','Smile by the Park','7 Park Avenue, Sampleville','daily 10:00–19:00');
INSERT INTO specialties (name) VALUES
 ('Hygiene'),('General dentistry'),('Surgery'),('Prosthetics'),('Orthodontics');
INSERT INTO doctors (source_key, full_name, branch_id)
SELECT k, n, b.id FROM (VALUES
 ('d1','Dr. Alice Sample','north'), ('d2','Dr. John Filling','north'),
 ('d3','Dr. Peter Molar','park'),   ('d4','Dr. Vera Crown','park'),
 ('d5','Dr. Nina Brace','north')) v(k,n,bk) JOIN branches b ON b.source_key = bk;
INSERT INTO doctor_specialties
SELECT d.id, s.id FROM (VALUES ('d1','Hygiene'),('d1','General dentistry'),('d2','General dentistry'),
 ('d3','Surgery'),('d4','Prosthetics'),('d5','Orthodontics')) v(k,n)
JOIN doctors d ON d.source_key = k JOIN specialties s ON s.name = n;
INSERT INTO services (branch_id, specialty_id, name_key, name, price, is_from, price_text)
SELECT b.id, s.id, lower(v.n), v.n, v.p, v.f, CASE WHEN v.f THEN 'from ' ELSE '' END || '$' || v.p
FROM (VALUES
 ('Hygiene','Check-up and consultation',50,false), ('Hygiene','Professional cleaning',120,false),
 ('Hygiene','Fluoride treatment',40,false),        ('Hygiene','Teeth whitening',300,true),
 ('General dentistry','Cavity filling',150,true),  ('General dentistry','Root canal treatment',600,true),
 ('General dentistry','Filling replacement',130,true), ('General dentistry','Cosmetic bonding',250,true),
 ('Surgery','Tooth extraction',150,true),          ('Surgery','Wisdom tooth extraction',300,true),
 ('Surgery','Dental implant',1500,true),           ('Surgery','Gum graft',700,true),
 ('Prosthetics','Porcelain-fused-to-metal crown',800,false), ('Prosthetics','Zirconia crown',1200,false),
 ('Prosthetics','Veneer',1000,true),               ('Prosthetics','Removable denture',900,true),
 ('Orthodontics','Orthodontist consultation',60,false), ('Orthodontics','Metal braces',3000,true),
 ('Orthodontics','Clear aligners',4000,true),      ('Orthodontics','Retainer',250,false)
) v(sp,n,p,f) JOIN specialties s ON s.name = v.sp CROSS JOIN branches b;
SELECT generate_slots(14);
