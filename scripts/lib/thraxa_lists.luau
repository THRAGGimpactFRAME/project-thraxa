--!strict
-- Project THRAXA: model lists for the world-goods sweep (moved out of project_thraxa.luau). Goes in scripts\lib\.

-- Game-world valuables lying around the base (Kerosene "Valuables & Contraband" objects).
local WORLD_LOOT_MODELS = {
	"0x5D3E5F88ECF05A3B", -- vise-validate: model-hash prop_am_coke_crackpipe_01a
	"0xFFD622863877DD1F", -- vise-validate: model-hash prop_am_ammo_box_02a
	"0x679E37CF8C145FBF", -- vise-validate: model-hash prop_am_ammo_box_tall_carry_01a
	"0xE3BD022442AA9D40", -- vise-validate: model-hash prop_am_ammo_crate_02a
	"0x5EF6710C3C8B3E64", -- vise-validate: model-hash prop_am_ammo_row_stronghold_09a
	"0xB47FB88F91FD9F9D", -- vise-validate: model-hash prop_am_bong_01a
	"0x53442208CADE38BC", -- vise-validate: model-hash prop_am_cigarette_01a
	"0x8C1460D37D550A37", -- vise-validate: model-hash prop_am_cigarettes_redwood_01a
	"0x835467D409DEC45F", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_01f
	"0x53F5C08B01E85891", -- vise-validate: model-hash prop_am_com_drugs_coke_bagged_mymy_01a
	"0xB1DBBDCB99195042", -- vise-validate: model-hash prop_am_com_pills_bottle_02a
	"0x6BC3A79733DE9934", -- vise-validate: model-hash prop_am_jewel_bust_02a
	"0x5F99F9E7ED86C391", -- vise-validate: model-hash prop_am_jewel_watch_01b
	"0x954972CC61470DE4", -- vise-validate: model-hash prop_am_joint_01a
	"0x5C0492435044971C", -- vise-validate: model-hash prop_am_ped_handcuffs_fuzzy_01a
	"0xF5C7BE9DAE2E47C6", -- vise-validate: model-hash prop_am_pu_ammo_box_smg_01b
	"0xDD67B85D5B973470", -- vise-validate: model-hash prop_am_rob_lockbox_03a
	"0x1BEED6BAC0323AC3", -- vise-validate: model-hash prop_am_rob_lockbox_03b
	"0x2801CE58677FBCA4", -- vise-validate: model-hash prop_am_rob_safe_reinforced_medium_01a
	"0x10D757795C5F219D", -- vise-validate: model-hash prop_am_rollingpapers_wrenched_01b
	"0xE39523ADD46AB9CD", -- vise-validate: model-hash prop_am_vape_02a
	"0x812C1C392D0BB0B1", -- vise-validate: model-hash prop_am_vape_02b
	"0xDD54AC8DC11B131C", -- vise-validate: model-hash prop_am_ammo_box_01a
	"0x5C76EE598EAB7D53", -- vise-validate: model-hash prop_am_ammo_box_01b
	"0x8581FCFA6E469B58", -- vise-validate: model-hash prop_am_ammo_box_02b
	"0xE482E9AF5D6CC0FF", -- vise-validate: model-hash prop_am_ammo_box_03b
	"0x9CC5FA3E983CF1A2", -- vise-validate: model-hash prop_am_ammo_box_04a
	"0x9CDD2551BEAFAF9D", -- vise-validate: model-hash prop_am_ammo_box_06a
	"0x84375986A7A450B2", -- vise-validate: model-hash prop_am_ammo_box_handgun_01a
	"0xB333ECED72496E71", -- vise-validate: model-hash prop_am_ammo_box_shotgun_01a
	"0xBF62EDEBBDCEF348", -- vise-validate: model-hash prop_am_ammo_crate_03a
	"0x3E7A7C9150B7B775", -- vise-validate: model-hash prop_am_bong_01b
	"0x37A36CD779748E69", -- vise-validate: model-hash prop_am_bong_02a
	"0xD8719B81365AB565", -- vise-validate: model-hash prop_am_cigarbox_coriolanus_01a
	"0xD2960F943FE78433", -- vise-validate: model-hash prop_am_cigarbox_espinosa_01a
	"0x8A2436A9EADEFD4E", -- vise-validate: model-hash prop_am_cigarette_packet_open_01a
	"0x86020E88E072B930", -- vise-validate: model-hash prop_am_cigarettes_no_13_01b
	"0x2E345875EDACE45B", -- vise-validate: model-hash prop_am_cigarettes_no_13_01c
	"0xEB5EAE4A1DEA17EA", -- vise-validate: model-hash prop_am_cigarettes_redwood_large_01a
	"0x665DAF2B1DE58C25", -- vise-validate: model-hash prop_am_cigarettes_sphynx_01c
	"0xA1360BD78B054A34", -- vise-validate: model-hash prop_am_coke_bag_01a
	"0x67C553ACBD0F2011", -- vise-validate: model-hash prop_am_coke_bale_01a
	"0x303A0F13D03C920C", -- vise-validate: model-hash prop_am_coke_flamingo_01a
	"0x490CD0445D57C496", -- vise-validate: model-hash prop_am_coke_mirror_01a
	"0xABBC0CD7075A8806", -- vise-validate: model-hash prop_am_com_cash_clip_pocket_01a
	"0x1C98EAD6BDF2E1C0", -- vise-validate: model-hash prop_am_com_cash_clip_pocket_01b
	"0xE80FA4F45C021B76", -- vise-validate: model-hash prop_am_com_cash_envelope_pocket_01a
	"0xEFFFD54F1D2716A5", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_01a
	"0x87404901322AE615", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_01b
	"0x02F0A54EDC3001D2", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_01d
	"0xA52EB6EE3D6D2989", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_02a
	"0x4AC0C875D0CA22B7", -- vise-validate: model-hash prop_am_com_cash_pile_used_01a
	"0x7B6FEE9FCA26241B", -- vise-validate: model-hash prop_am_com_cash_pile_used_02a
	"0x12607DC663ABA62B", -- vise-validate: model-hash prop_am_com_cash_pile_used_03a
	"0xA58F01EEDEA115E1", -- vise-validate: model-hash prop_am_com_cash_pile_used_04a
	"0xC8EBED70ABE6C7A3", -- vise-validate: model-hash prop_am_com_cash_roll_pocket_01a
	"0x700A7B9C80F38305", -- vise-validate: model-hash prop_am_com_drugs_coke_bagged_01a
	"0x016D1AEB8A3E48D9", -- vise-validate: model-hash prop_am_com_drugs_coke_bagged_01b
	"0xB70B0947AD626E7B", -- vise-validate: model-hash prop_am_com_drugs_mushrooms_bagged_01a
	"0xFD9524DB2F9E8205", -- vise-validate: model-hash prop_am_com_drugs_pharma_bagged_01a
	"0x6617D8869E9FB710", -- vise-validate: model-hash prop_am_com_drugs_weed_bagged_01a
	"0x823152072B6C8DDD", -- vise-validate: model-hash prop_am_com_gun_oil_01a
	"0xE1D0A079AD120A70", -- vise-validate: model-hash prop_am_gun_bag_pile_01a
	"0xC6511631BAFC6B26", -- vise-validate: model-hash prop_am_gun_boxed_02a
	"0x39599C45DA9FBC89", -- vise-validate: model-hash prop_am_gun_boxed_02b
	"0x901409D8EE363C81", -- vise-validate: model-hash prop_am_guncase_01a
	"0xED6D9CB933D3C6D8", -- vise-validate: model-hash prop_am_guncase_02a
	"0x6B318B06FA040809", -- vise-validate: model-hash prop_am_guncase_03a
	"0x789B7D7B870A91CC", -- vise-validate: model-hash prop_am_guncase_06a
	"0xCF9658BC3C820DF2", -- vise-validate: model-hash prop_am_guncase_07a
	"0xEEB9FE0470565D16", -- vise-validate: model-hash prop_am_gunstore_wall_target_01a
	"0xD9DE7F4F8117E4BB", -- vise-validate: model-hash prop_am_gunstore_wall_target_01b
	"0xB505089B940112BD", -- vise-validate: model-hash prop_am_jewel_bust_01a
	"0x360397FB34859800", -- vise-validate: model-hash prop_am_jewel_bust_01b
	"0xAF86E0A79BD1E643", -- vise-validate: model-hash prop_am_jewel_bust_01c
	"0x2D1AFEA141BA7EF0", -- vise-validate: model-hash prop_am_jewel_bust_02b
	"0x0BFF230EA48D183A", -- vise-validate: model-hash prop_am_jewel_earring_01b
	"0x42AAFC298A21FBA0", -- vise-validate: model-hash prop_am_jewel_mirror_01a
	"0x6FE7B908D7B296D7", -- vise-validate: model-hash prop_am_jewel_mug_01a
	"0x0F9AD4AE26839A80", -- vise-validate: model-hash prop_am_jewel_necklace_02a
	"0xDC7CE92A3A44B3DE", -- vise-validate: model-hash prop_am_jewel_watch_02a
	"0xD90F8AF7C9E4AE63", -- vise-validate: model-hash prop_am_kiosk_cigar_box_01a
	"0xFF3345D5AAB14498", -- vise-validate: model-hash prop_am_kiosk_cigar_box_01b
	"0x0DB730966F0B2778", -- vise-validate: model-hash prop_am_kiosk_cigar_box_01c
	"0xC3FD797A0FA6A16C", -- vise-validate: model-hash prop_am_ped_cigar_01a
	"0x52470789E119F465", -- vise-validate: model-hash prop_am_pu_cigarbox_macizo_01a
	"0xD1F781C3A58215FB", -- vise-validate: model-hash prop_am_rob_lockbox_yacht_01b
	"0x5C5DD3FBE570FFE9", -- vise-validate: model-hash prop_am_rob_safe_reinforced_large_01a
	"0x40D2113B7CA3BF49", -- vise-validate: model-hash prop_am_rollingpapers_01a
	"0x356DBB12C5B7FE55", -- vise-validate: model-hash prop_am_rollingpapers_smokeprince_01a
	"0xDAD7B7F605AE851A", -- vise-validate: model-hash prop_am_rollingpapers_smokeprince_01b
	"0xA135AE9CA503F1B3", -- vise-validate: model-hash prop_am_rollingpapers_wrenched_01a
	"0xB30071AD3551D842", -- vise-validate: model-hash prop_am_rollingpapers_wrenched_01j
	"0x2D80DD96D59B9DE3", -- vise-validate: model-hash prop_am_tobacco_dripvape_01a
	"0xD5BA9767E47A2D2F", -- vise-validate: model-hash prop_am_tobacco_dripvape_02a
	"0x03AC4B71AB3967AF", -- vise-validate: model-hash prop_am_tobacco_vapeamin_02a
	"0x47EA6705CCD4B548", -- vise-validate: model-hash prop_am_tobacco_yukonsnuff_01a
	"0x062C98419A15F437", -- vise-validate: model-hash prop_am_vape_01b
	"0x8405560F40EDD54B", -- vise-validate: model-hash prop_am_weapon_gunmat_01a
}

-- More of the game's goods, by name (drugs, jewelry, cash, safes, guns) + ones the player flagged.
local WORLD_GOODS_NAMES = {
	"prop_am_brick_01a", "prop_am_weed_bag_01a", "prop_am_pill_bag_01a", "prop_am_drugs_bag_crystals_01a",
	"prop_am_com_drugs_coke_bagged_07a", "prop_am_com_drugs_ecstacy_bagged_01a", "prop_am_drug_bag_empty_01a",
	"prop_am_pill_packet_01a", "prop_am_rub_drugs_syringe_01a", "prop_am_weed_grinder_01a", "prop_am_weed_pipe_01a",
	"prop_am_display_jeweller_01f", "prop_am_display_jeweller_01k", "prop_am_excon_watch_crowex_01a",
	"prop_am_ld_dis_goldcoin_01a", "prop_am_con_bag_player_duffle_01a", "prop_am_con_bag_player_rucksack_01a",
	"prop_am_bag_laptop_01a", "prop_am_jewel_watch_01b",
}

return { WORLD_LOOT_MODELS = WORLD_LOOT_MODELS, WORLD_GOODS_NAMES = WORLD_GOODS_NAMES }
