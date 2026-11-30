\set ON_ERROR_STOP 0
insert into auth.users(id) values ('00000000-0000-0000-0000-00000000000a'),('00000000-0000-0000-0000-00000000000b'),('00000000-0000-0000-0000-00000000000c');
select count(*) as profiles_created from profiles;
insert into friendships values ('00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000b','00000000-0000-0000-0000-00000000000a','accepted',now(),now());
insert into flights(id,airline_iata,flight_number,service_date,origin_iata,dest_iata,stage) values
 ('10000000-0000-0000-0000-000000000001','5J','5J5054','2026-12-01','MNL','NRT','cruise'),
 ('10000000-0000-0000-0000-000000000002','PR','PR102','2026-12-05','MNL','HND','scheduled'),
 ('10000000-0000-0000-0000-000000000003','Z2','Z2441','2026-12-01','MNL','CEB','cruise');
insert into tracked_flights(user_id,flight_id,seat,booking_ref) values
 ('00000000-0000-0000-0000-00000000000b','10000000-0000-0000-0000-000000000001','12A','ABC123'),
 ('00000000-0000-0000-0000-00000000000b','10000000-0000-0000-0000-000000000002','3C','XYZ'),
 ('00000000-0000-0000-0000-00000000000a','10000000-0000-0000-0000-000000000003','1A','MINE');
insert into flight_positions(flight_id,recorded_at,lat,lon) values ('10000000-0000-0000-0000-000000000001',now(),20,125),('10000000-0000-0000-0000-000000000002',now(),14,121);

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
\echo '--- A: visible flights (expect 5J5054, Z2441)'
select flight_number from flights order by 1;
\echo '--- A: positions (expect 1)'
select count(*) from flight_positions;
\echo '--- A: tracked_flights (expect only own MINE)'
select booking_ref from tracked_flights;
\echo '--- A: friend_flights (expect 5J5054 only)'
select flight_number, stage from friend_flights;
\echo '--- A: friend alert for B ok, for C fails'
insert into friend_alerts(user_id,friend_id) values ('00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000b');
insert into friend_alerts(user_id,friend_id) values ('00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000c');
\echo '--- A: insert into flights fails'
insert into flights(airline_iata,flight_number,service_date,origin_iata,dest_iata) values ('PR','PR1','2026-12-01','MNL','CEB');
\echo '--- A requests C (ok); A tries to accept own request (0 rows)'
insert into friendships(user_a,user_b,requested_by) values ('00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000c','00000000-0000-0000-0000-00000000000a');
update friendships set status='accepted', accepted_at=now() where user_b='00000000-0000-0000-0000-00000000000c';
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
\echo '--- C: sees no flights, no friend_flights yet'
select count(*) from flights; select count(*) from friend_flights;
\echo '--- C accepts (1 row); C cannot change requested_by'
update friendships set status='accepted', accepted_at=now() where user_a='00000000-0000-0000-0000-00000000000a';
update friendships set requested_by='00000000-0000-0000-0000-00000000000c';
\echo '--- C: now sees A active flight Z2441'
select flight_number from friend_flights;
\echo '--- B: own tracked rows show seat'
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select seat from tracked_flights order by 1;
reset role;
\echo '--- landed at gate hides from friends'
update flights set stage='landed', actual_on_block=now() where flight_number='5J5054';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select count(*) as friend_flights_after_gate from friend_flights;
set role anon; select count(*) from friend_flights;
