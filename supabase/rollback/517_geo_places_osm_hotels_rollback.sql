-- Rollback for 517: removes the rows 517 inserted. No BEGIN/COMMIT.
DELETE FROM public.geo_places WHERE source = 'osm' AND provenance ->> 'batch' = '517';
