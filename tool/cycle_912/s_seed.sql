SELECT public._mwallet_post('00000000-0000-0000-0000-00000000000f','refusal_delivery_fee',-15,gen_random_uuid(),'fee',NULL);
SELECT public._mwallet_post('00000000-0000-0000-0000-00000000000b','refusal_delivery_fee',-15,gen_random_uuid(),'fee',NULL);
SELECT public._mwallet_post('00000000-0000-0000-0000-00000000000b','commission',-5,gen_random_uuid(),'comm',NULL);
SELECT public._mwallet_post('00000000-0000-0000-0000-00000000000c','refusal_delivery_fee',-15,gen_random_uuid(),'fee',NULL);
SELECT public._mwallet_post('00000000-0000-0000-0000-00000000000c','commission',-10,'00000000-0000-0000-0000-0000000000c1','comm',NULL);
SELECT public._mwallet_post('00000000-0000-0000-0000-00000000000c','commission_reversal',10,'00000000-0000-0000-0000-0000000000c1','reversal',NULL);
-- shop D: one refusal fee and a MANUAL adjustment whose reason merely starts like the rollback's
SELECT public._mwallet_post('00000000-0000-0000-0000-00000000000d','refusal_delivery_fee',-15,gen_random_uuid(),'fee',NULL);
SELECT public._mwallet_post('00000000-0000-0000-0000-00000000000d','adjust',7,NULL,'912 rollback: a manual goodwill credit, not written by the rollback',NULL);
