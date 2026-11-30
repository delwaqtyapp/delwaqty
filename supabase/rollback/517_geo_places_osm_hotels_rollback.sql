-- Rollback for 517: deletes only the rows inserted by 517 (provenance batch 517). The 64 geo_places rows that existed before stay untouched. No BEGIN/COMMIT.
DELETE FROM public.geo_places WHERE source = 'osm' AND provenance ->> 'batch' = '517';
