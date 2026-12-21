-- One-time fill of BV Status on old Bureau Veritas records, from the text already on them. Only where the meaning is clear,
-- and only where BV Status is empty (none were filled before this ran, so it can be undone by clearing those records).
drop table if exists bv_fill;
create temp table bv_fill as
with bv as (
  select o.* from opportunities o
  where o.bv_status is null and (o.service_line is not null
    or exists (select 1 from opportunity_principals op join principals p on p.id = op.principal_id where op.opportunity_id = o.id and p.name ilike '%veritas%')
    or exists (select 1 from principals p where p.id = o.po_principal_id and p.name ilike '%veritas%'))
), t as (
  select id, coalesce(win_lose,'pending') w, rfq_status rs, po_number, coalesce(lose_reason,'') lr,
    coalesce(substring(notes from 'Status update:[ ]*([^\n]+)'),
             (select a.note from activities a where a.opportunity_id = bv.id order by a.created_at desc limit 1), '') su
  from bv
)
select id, case
  when w = 'won' then case when coalesce(po_number,'') <> '' then 'PO received' end   -- no PO number typed: left blank
  when w = 'lost' then case
    when lr ~* '\yPEC\y|registration|mandatory' then 'PEC or registration requirement not met'
    when lr ~* 'technical(ly)? (disqualif|not approved)' then 'Technically disqualified'
    when lr ~* 'directly' then 'BV quoted the client directly'
    when lr ~* 'not satisfied' then 'Client unhappy with earlier BV service'
    when lr ~* 'price|commercially|second lowest' then 'Lost on price'
    when lr ~* 'not in (bv |their )?(.{0,20})scope|capabilit|regret' then 'Not in BV scope, capability or qualification'
    when lr ~* 'no response.{0,20}bv|bv.{0,30}(did not|could not)|did not participate|not parti?c|timely' then 'BV responded late or not at all'
    when lr ~* 'cancel|re-?tender' then 'Cancelled or retendered by client'
    when lr ~* 'awarded to|someone else|competitor' then 'Lost to competitor'
  end
  else case
    when su ~* 'on hold' then 'On hold by client'
    when su ~* 'revised|revision|negotiat|discount' then 'Revised quote or negotiation'
    when su ~* 'management.{0,20}approval|approval.{0,20}management' then 'Waiting for management approval'
    when su ~* 'clarification|site visit|quer(y|ies)' then 'Clarification or site visit pending'
    when su ~* 'under (client )?(evaluation|review)|evaluating' then 'Under client evaluation'
    when su ~* 'follow(ing|ed)?[ -]?up (with )?(the )?client|client feedback|awaiting client' then 'Following up with client'
    when su ~* '(quote|quotation|proposal|offer) (has been )?submitted|submitted to (the )?client' then 'Quote submitted to client'
    when su ~* 'regional team|if bv can' then 'Checking if BV can offer the service'
    when su ~* 'tender|pre-?qual' then 'Tender or pre-qualification in progress'
    when su ~* 'await(ing|ed).{0,15}bv|bv (is |to )(submit|prepar|working)' then 'Waiting for BV quote'
    when su ~* '(forwarded|shared|sent) (to|with) bv' then 'RFQ forwarded to BV'
    when rs = 'offer_submitted' then 'Quote submitted to client'
  end
end as st
from t;
update opportunities o set bv_status = f.st from bv_fill f where o.id = f.id and f.st is not null and o.bv_status is null;
-- Run on 21/12/2026: 136 records filled, 87 left blank.
