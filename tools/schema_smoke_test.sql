-- Each block must FAIL with the named constraint; the DO block raises if it unexpectedly succeeds.
\set ON_ERROR_STOP 1
INSERT INTO accounts(id, display_name, ask_public_key, recovery_verifier)
VALUES ('00000000-0000-7000-8000-000000000001','A','\x01','\x01'),
       ('00000000-0000-7000-8000-000000000002','B','\x01','\x01');
INSERT INTO usernames(normalized, display_form, account_id, state) VALUES ('lerato.m','Lerato.M','00000000-0000-7000-8000-000000000001','active');
INSERT INTO devices(id, account_id, platform, auth_public_key, mls_signature_key)
VALUES ('00000000-0000-7000-8000-0000000000d1','00000000-0000-7000-8000-000000000001','android','\x01','\x01');
INSERT INTO conversations(id, kind, mls_group_id) VALUES ('00000000-0000-7000-8000-0000000000c1','group','\x01');
INSERT INTO messages(conversation_id, seq, sender_device_id, client_msg_id, content_type, epoch, ciphertext, size_bytes, expires_at)
VALUES ('00000000-0000-7000-8000-0000000000c1',1,'00000000-0000-7000-8000-0000000000d1','00000000-0000-7000-8000-00000000aaa1','commit',1,'\x01',1, now()+interval '30 days');

CREATE FUNCTION expect_fail(sql text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  BEGIN EXECUTE sql; EXCEPTION WHEN others THEN RAISE NOTICE 'ok (rejected): % -> %', label, SQLERRM; RETURN; END;
  RAISE EXCEPTION 'constraint NOT enforced: %', label;
END $$;

SELECT expect_fail($q$INSERT INTO usernames VALUES ('Lerato','x',NULL,'reserved')$q$, 'uppercase username');
SELECT expect_fail($q$INSERT INTO usernames VALUES ('a..b','x',NULL,'reserved')$q$, 'consecutive dots');
SELECT expect_fail($q$INSERT INTO usernames VALUES ('.abc','x',NULL,'reserved')$q$, 'leading dot');
SELECT expect_fail($q$INSERT INTO usernames VALUES ('ab','x',NULL,'reserved')$q$, 'too short');
SELECT expect_fail($q$INSERT INTO usernames VALUES ('second','x','00000000-0000-7000-8000-000000000001','active')$q$, 'two active usernames per account');
SELECT expect_fail($q$INSERT INTO messages VALUES ('00000000-0000-7000-8000-0000000000c1',2,'00000000-0000-7000-8000-0000000000d1','00000000-0000-7000-8000-00000000aaa2','commit',1,'\x01',1,now(),now())$q$, 'second commit in same epoch');
SELECT expect_fail($q$INSERT INTO messages VALUES ('00000000-0000-7000-8000-0000000000c1',3,'00000000-0000-7000-8000-0000000000d1','00000000-0000-7000-8000-00000000aaa1','application',1,'\x01',1,now(),now())$q$, 'duplicate client_msg_id (idempotency)');
SELECT expect_fail($q$INSERT INTO media_objects(id,purpose,encrypted,size_bytes) VALUES (gen_random_uuid(),'message',false,10)$q$, 'unencrypted private media');
SELECT expect_fail($q$INSERT INTO stories(id,author_id,audience,kind,created_at,expires_at) VALUES (gen_random_uuid(),'00000000-0000-7000-8000-000000000001','public','text',now(),now()+interval '25 hours')$q$, 'story longer than 24h');
SELECT expect_fail($q$INSERT INTO conversations(id,kind,mls_group_id) VALUES (gen_random_uuid(),'direct','\x02')$q$, 'direct conversation without pair key');
SELECT expect_fail($q$INSERT INTO communities(id,handle,name,visibility,join_mode) VALUES (gen_random_uuid(),'club','Club','private','open')$q$, 'private community with open join');

-- Phase 4/5 additions (ADR-023, ADR-024)
INSERT INTO phone_bindings VALUES ('00000000-0000-7000-8000-000000000001', decode(repeat('ab',32),'hex'), '\x01', 'ZA', 1, now());
SELECT expect_fail($q$INSERT INTO phone_bindings VALUES ('00000000-0000-7000-8000-000000000002', decode(repeat('ab',32),'hex'), '\x01', 'ZA', 1, now())$q$, 'same phone number on two accounts');
SELECT expect_fail($q$INSERT INTO phone_bindings VALUES ('00000000-0000-7000-8000-000000000002', '\x0102', '\x01', 'ZA', 1, now())$q$, 'raw/short phone value instead of HMAC');
SELECT expect_fail($q$INSERT INTO otp_challenges(id,phone_lookup,purpose,code_hash,device_fingerprint,attempts,channel,expires_at) VALUES (gen_random_uuid(),'\x01','register','\x01','\x01',6,'sms',now()+interval '5 minutes')$q$, 'more than 5 OTP attempts');
SELECT expect_fail($q$INSERT INTO otp_challenges(id,phone_lookup,purpose,code_hash,device_fingerprint,channel,expires_at) VALUES (gen_random_uuid(),'\x01','register','\x01','\x01','sms',now()+interval '1 hour')$q$, 'OTP valid longer than 10 minutes');
SELECT expect_fail($q$INSERT INTO recovery_requests(id,account_id,method,eligible_at) VALUES (gen_random_uuid(),'00000000-0000-7000-8000-000000000001','phone_wait',now()+interval '1 day')$q$, 'phone recovery without 7-day wait');
SELECT expect_fail($q$INSERT INTO status_mutes VALUES ('00000000-0000-7000-8000-000000000001','00000000-0000-7000-8000-000000000001')$q$, 'muting yourself');
