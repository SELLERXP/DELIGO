-- Correct only the verified malformed translation; preserve category ID and linked menu items.
update public.deligo_test_food_categories set name_fr='Cuisine algérienne',revision=gen_random_uuid() where name_en='Algerian food' and name_fr='Cuisine algÃ©rienne';
