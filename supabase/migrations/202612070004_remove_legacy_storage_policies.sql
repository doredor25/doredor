-- Eski social_features migration'ındaki reel-videos yazma politikaları,
-- yeni MIME/boyut denetimlerini OR mantığıyla baypas etmesin.
drop policy if exists reel_videos_public_read on storage.objects;
drop policy if exists reel_videos_insert_own on storage.objects;
drop policy if exists reel_videos_update_own on storage.objects;
drop policy if exists reel_videos_delete_own on storage.objects;
