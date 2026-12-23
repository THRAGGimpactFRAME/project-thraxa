--!strict
-- Project THRAXA, second file: road blocks, spike traps, the guards' prep zone and the pink zone wall.
-- Lives in scripts/lib/ and is loaded by project_thraxa.luau (VISE takes scripts of 256 KB at most, and
-- the main file is close to that). init() is handed what it needs from the main file.
type Spot = { x: number, y: number, z: number, h: number? }
local X: any = {
	block = { cars = {}, done = {}, strips = {}, lockAt = {}, locked = {} }, -- this round's road block and spike trap cars and strips
	prepWarned = false,
	STRIP = "",
	OUTLINE = { building = true, prepzone = true, floor1 = true, floor2 = true, floor3 = true, policezone = true, escape = true }, -- marks that are corners of an outline
	wallOff = false, -- the ' key hides the pink wall
	PIECES = 4, -- strips laid end to end across the road (one is 1.9 m)
}

-- Every vehicle model the round's clean-up looks for around the base.
X.VEHICLE_MODELS = {
	"0x9132B1FA6B156C7C", -- vise-validate: model-hash emerus
	"0x53A3F4AE497E0C3B", -- vise-validate: model-hash furia
	"0xC5DFEB180225A12A", -- vise-validate: model-hash tempesta
	"0x98616824B640027A", -- vise-validate: model-hash thrax
	"0xB6D4DCD1E5ACCBE0", -- vise-validate: model-hash vitello
	"0xE2DB600C92AC9F01", -- vise-validate: model-hash zorrusso
	"0x96F79E5E3405B7E9", -- vise-validate: model-hash coquette4
	"0x4892BE1F9E76DE37", -- vise-validate: model-hash banshee
	"0xAB50F48174204E80", -- vise-validate: model-hash carbonizzare
	"0xF061C09618DF81F2", -- vise-validate: model-hash comet7
	"0xD13C87879EDBAE35", -- vise-validate: model-hash cometretro
	"0xEAAF21F38026627D", -- vise-validate: model-hash coquette
	"0xD3A19CECE719C563", -- vise-validate: model-hash elegy
	"0x45F41128D3E3CCE2", -- vise-validate: model-hash growler
	"0xFC18EF4CCE88602D", -- vise-validate: model-hash italirsx
	"0x910B1F8191B0BE04", -- vise-validate: model-hash jugular
	"0xE37CF089BDAFE9F0", -- vise-validate: model-hash neon
	"0xA7F6AF9F0637077C", -- vise-validate: model-hash cheetah2
	"0xD71B36A1BD18A62C", -- vise-validate: model-hash coquette2
	"0xE0E74980BEB45423", -- vise-validate: model-hash devanity
	"0x263BED25BE0A4AFA", -- vise-validate: model-hash impaler6
	"0x541613F9417C82BA", -- vise-validate: model-hash infernus2
	"0xEBFC100021CE01E2", -- vise-validate: model-hash lasso
	"0x7BC49229355A3150", -- vise-validate: model-hash mambagt
	"0x3FF96578A9E94CCE", -- vise-validate: model-hash manana
	"0xB0BE6E84D970FC62", -- vise-validate: model-hash parkland
	"0x4956E53AFB9AE09A", -- vise-validate: model-hash sentinelclassic2
	"0xE5735C4129014981", -- vise-validate: model-hash stanier55
	"0x4491DD0C59FF2889", -- vise-validate: model-hash sungrazer
	"0x78BDE0055076A5DE", -- vise-validate: model-hash woodland
	"0x4D7D198C1208432D", -- vise-validate: model-hash wymankitcar
	"0x5E9E7A5F19DC7A1A", -- vise-validate: model-hash buccaneer
	"0x6B51DDE796318472", -- vise-validate: model-hash chino
	"0xA6476A758597B199", -- vise-validate: model-hash deviant
	"0x01A1AE9AB2380F78", -- vise-validate: model-hash dominator
	"0x72D7BF7ED381CA0C", -- vise-validate: model-hash dominator9
	"0x5C47104599AA0B25", -- vise-validate: model-hash dominatorclassic
	"0x1E4C5B339626C217", -- vise-validate: model-hash gauntlet4
	"0x89A0FB6C8537830E", -- vise-validate: model-hash gauntlet5
	"0x7D409A35DAD5745B", -- vise-validate: model-hash phoenix
	"0xFD7543F31248CA3A", -- vise-validate: model-hash ruiner
	"0x48AE8B3AD2BCF538", -- vise-validate: model-hash stallion
	"0x72439F02BA1A9AC3", -- vise-validate: model-hash transgressor
	"0x3D45E1E69EC09232", -- vise-validate: model-hash tulip
	"0x606B327520962239", -- vise-validate: model-hash tulip2
	"0x4D2A4F546914F0A4", -- vise-validate: model-hash vamos
	"0x81C17FD1616D25F4", -- vise-validate: model-hash akane
	"0xDA58F0E6EFC40711", -- vise-validate: model-hash animus
	"0x6CA96923A869BA29", -- vise-validate: model-hash arcturus
	"0x3E06C57806FDECD2", -- vise-validate: model-hash asterope2
	"0x2C2AED8CDC208C27", -- vise-validate: model-hash blista2
	"0xF2AE22B4FF884488", -- vise-validate: model-hash bogan
	"0x4A107770FE63D53A", -- vise-validate: model-hash buffalo
	"0x006FB8715D528CAE", -- vise-validate: model-hash buffalo6
	"0x08B52B6B0C6D8F2C", -- vise-validate: model-hash chavosxs
	"0x321B763D05866BAD", -- vise-validate: model-hash cypher
	"0xC9B18CF6B7CCF553", -- vise-validate: model-hash dominator7
	"0x23C17EE8ED35894A", -- vise-validate: model-hash drafter
	"0x8DB3B5E206EACA67", -- vise-validate: model-hash emperor
	"0x096412BE222F408B", -- vise-validate: model-hash feroci
	"0xD8AD81C94214C243", -- vise-validate: model-hash fr36
	"0x4C4015FEB328AF2C", -- vise-validate: model-hash futo
	"0x1A57DBC37E9F7092", -- vise-validate: model-hash greta
	"0xD9B8ECE077B55D68", -- vise-validate: model-hash grouse
	"0xD15B07BA93B816BD", -- vise-validate: model-hash hermes
	"0x2F81C06CC0A606B0", -- vise-validate: model-hash hustler
	"0xA8F68CE7E46E0D83", -- vise-validate: model-hash impaler5
	"0xF859BABFBA9680C7", -- vise-validate: model-hash intruder
	"0xDFEDAFE6AF0544CA", -- vise-validate: model-hash jubilee
	"0xE72C86983FEF4C16", -- vise-validate: model-hash lowline
	"0xD955DFF62D34D472", -- vise-validate: model-hash meritlx
	"0xD97CB42A0C5CC67D", -- vise-validate: model-hash paragon
	"0xF213540D1A44A7F7", -- vise-validate: model-hash penumbra
	"0xAB82B7E169E2278E", -- vise-validate: model-hash penumbraff
	"0x3907B800D6180FB1", -- vise-validate: model-hash pmp700
	"0x334A71C4C0F2E29E", -- vise-validate: model-hash primo
	"0xF2126B1FE8E6E83C", -- vise-validate: model-hash raiden
	"0x503D4B6178ED53FF", -- vise-validate: model-hash schafter3
	"0xFC18BB001EEEAB2F", -- vise-validate: model-hash schafters
	"0x2334AD44ED971FF4", -- vise-validate: model-hash schutzen
	"0xC5101D817A676095", -- vise-validate: model-hash slamvan
	"0x72373068D9E0599E", -- vise-validate: model-hash stanier
	"0xBF0A70C52349C98F", -- vise-validate: model-hash stanierg2
	"0x370BE17E0B6B7ED5", -- vise-validate: model-hash sugoi
	"0x17E47FD641C94862", -- vise-validate: model-hash sultan
	"0x973E6181F0D879DD", -- vise-validate: model-hash tailgater2
	"0xCAD62DB35E82D608", -- vise-validate: model-hash vectre
	"0x30034415462A23E1", -- vise-validate: model-hash vigero3
	"0xFD47A5EC186F2E11", -- vise-validate: model-hash vstr
	"0xB30F87FE30CA5AC0", -- vise-validate: model-hash willard
	"0xE35F4C932B2E9C3F", -- vise-validate: model-hash windsor2
	"0x460AE9E4BC7992D1", -- vise-validate: model-hash zion2
	"0x96CED66C211414ED", -- vise-validate: model-hash aleutian
	"0xF6A2671DB763F034", -- vise-validate: model-hash allander
	"0x233129AD7F008CCF", -- vise-validate: model-hash astron
	"0xAC66DA55BED1EB5F", -- vise-validate: model-hash baller2
	"0x40992EE4E6B8203D", -- vise-validate: model-hash baller8
	"0x81BDC927EE9C8D03", -- vise-validate: model-hash bison
	"0x090032E09079F6FE", -- vise-validate: model-hash bison1800
	"0x8F3AF4A6D6096AE5", -- vise-validate: model-hash bison3800
	"0x9F29DF31FB88898F", -- vise-validate: model-hash bison900
	"0x5003005B5D442414", -- vise-validate: model-hash bobcatxl
	"0x72FF33CB56CBAFCB", -- vise-validate: model-hash caracara4x4
	"0xE10EC77986103679", -- vise-validate: model-hash cavalcade3
	"0xDEAC79748CD8CB2C", -- vise-validate: model-hash contender
	"0xAEBBE86DFF3FAC68", -- vise-validate: model-hash crawler
	"0xB9B9435DF4F32CE5", -- vise-validate: model-hash declasse500
	"0x109C27150483CB0F", -- vise-validate: model-hash dorado
	"0x2E0B7176D1978A5C", -- vise-validate: model-hash dubsta
	"0x65A46D35B8A9CFAD", -- vise-validate: model-hash ganado
	"0x1226EFAFEE3CCE80", -- vise-validate: model-hash granger
	"0xEAA63C6E490A96D5", -- vise-validate: model-hash granger3600lx
	"0x879E06ECBD2569E2", -- vise-validate: model-hash gresleyxt
	"0xFDF0D712CD97F52C", -- vise-validate: model-hash hellion
	"0x42DC813EB4C33611", -- vise-validate: model-hash kamacho
	"0x0969E976D376E60B", -- vise-validate: model-hash landstalker2
	"0xAB8A9425D879B1C4", -- vise-validate: model-hash montagne
	"0xF8725D4D916C3935", -- vise-validate: model-hash montagnepu
	"0xA50F1E0137DD851F", -- vise-validate: model-hash montagnexl
	"0x0BF60E4074345147", -- vise-validate: model-hash picador
	"0xFDC2384703533C75", -- vise-validate: model-hash rancher
	"0xE6D023B848F1A02C", -- vise-validate: model-hash rebel
	"0x98DF87F7F6F8963D", -- vise-validate: model-hash reblagts
	"0x2C53994D504CB073", -- vise-validate: model-hash reclaimer
	"0x272CFEA2B47C0A26", -- vise-validate: model-hash reclaimerclassic
	"0x1798B68C10F9C5D6", -- vise-validate: model-hash riata
	"0xFD9FB6022CD2E727", -- vise-validate: model-hash riataclassic
	"0x5414B212485DF7C9", -- vise-validate: model-hash sandking_4dr
	"0x0BC314DB3E5FF14F", -- vise-validate: model-hash sandkingxt
	"0xA01897A6CC17886A", -- vise-validate: model-hash toros
	"0xB74B3DC9EF39491E", -- vise-validate: model-hash walton
	"0x4BAA0F622BBAB2AD", -- vise-validate: model-hash xls
	"0x3A3B70BC9FAEDEE9", -- vise-validate: model-hash yosemite
	"0x896C98E9E590C2EB", -- vise-validate: model-hash yosemite1500
	"0xAE4C6DB4025AB2FE", -- vise-validate: model-hash bandito
	"0xE1548070616D0EAA", -- vise-validate: model-hash bfinjection4
	"0x6034E585C058FD02", -- vise-validate: model-hash bison4
	"0xFDA9BEA1D416F987", -- vise-validate: model-hash blast
	"0xF72D33977C9E3BBB", -- vise-validate: model-hash blazer4
	"0x10B562DEC1E138AA", -- vise-validate: model-hash dominatorbuggy
	"0x218ED6596DF2B209", -- vise-validate: model-hash marshall
	"0xBFB1B6CF400D352A", -- vise-validate: model-hash mesa
	"0x047F7E807B407545", -- vise-validate: model-hash outlaw
	"0x1064EA864C37F874", -- vise-validate: model-hash swamp
	"0x4B82320CC5293143", -- vise-validate: model-hash verus
	"0x37BBC46694970469", -- vise-validate: model-hash wastelander
	"0x303FCE14BF767611", -- vise-validate: model-hash alvinov1
	"0x64C00B97DCD65192", -- vise-validate: model-hash aphid
	"0x94A0AD092C470C9D", -- vise-validate: model-hash avarus
	"0x70D54E4D43616BCB", -- vise-validate: model-hash bmx
	"0x736D06980A834213", -- vise-validate: model-hash carbonrs
	"0x0664E3ECEF2012C2", -- vise-validate: model-hash cliffhanger
	"0xC90B5928E300DA7F", -- vise-validate: model-hash cruiser
	"0x475005FA83394E3E", -- vise-validate: model-hash crusher
	"0xBBE573F0B7DA49A8", -- vise-validate: model-hash double
	"0x8EA8FC103C513F9A", -- vise-validate: model-hash eboost
	"0xC63881012176A9D4", -- vise-validate: model-hash enduro
	"0x80E3E11FE143AFD4", -- vise-validate: model-hash erode
	"0x87B6C9B709DD0B2F", -- vise-validate: model-hash esskey
	"0xC7F646CD87F9A2F4", -- vise-validate: model-hash fcr
	"0x3E6C5CF47EB6609D", -- vise-validate: model-hash lectro
	"0x51FE21298AB08763", -- vise-validate: model-hash lombike
	"0x502184DCCEADEC47", -- vise-validate: model-hash manchez
	"0x3CBD42C50F146E14", -- vise-validate: model-hash mobilityscooter
	"0xA31EFFE428B7274C", -- vise-validate: model-hash nightblade2
	"0xA4E829B7E368EF47", -- vise-validate: model-hash nimbe
	"0x036FE6FD0A3959A0", -- vise-validate: model-hash pulsebike
	"0x5CC62112F58B4E42", -- vise-validate: model-hash ragno
	"0x10D323D555AC74DB", -- vise-validate: model-hash sanchez
	"0xB8A9409BD69C586C", -- vise-validate: model-hash scorcher
	"0x074C429DDE950BC5", -- vise-validate: model-hash sfb1000
	"0x9E726DFFC8D22DEC", -- vise-validate: model-hash sovereign107
	"0xC6886898E7AAE4AF", -- vise-validate: model-hash tribike
	"0x7F6580222551992E", -- vise-validate: model-hash wheelchair
	"0xABC6A0AF403D7B74", -- vise-validate: model-hash zombieb
	"0x3B0670BEA7102573", -- vise-validate: model-hash ambulance
	"0x4987C27AFC041E6D", -- vise-validate: model-hash ambulance2
	"0x3E44C05A19E2EBBD", -- vise-validate: model-hash apc
	"0x813B4B530E463889", -- vise-validate: model-hash brigade
	"0x27169B29EB40B641", -- vise-validate: model-hash cargobob
	"0x12AD0BECCB5DE87C", -- vise-validate: model-hash coastguard
	"0x785D0AEFE4DFABBB", -- vise-validate: model-hash crake
	"0x9F174535F0776A5B", -- vise-validate: model-hash firetruk2
	"0x6C0088BE0B1440A1", -- vise-validate: model-hash lazer
	"0x4F973E5E23201EB3", -- vise-validate: model-hash patriot3
	"0x58FC7079F9A30ABA", -- vise-validate: model-hash polmav
	"0x833F7939ECB6A4E3", -- vise-validate: model-hash rhino
	"0x4F0A932DE35A0E73", -- vise-validate: model-hash ridgway
	"0x0BB9FDEFC4BDE3DB", -- vise-validate: model-hash riot
	"0xBD6121AD56729DC4", -- vise-validate: model-hash stockade
	"0x8BE72B3190F3264E", -- vise-validate: model-hash valkyrie
	"0x964E35F77D2E6F77", -- vise-validate: model-hash buzzard
	"0x7261F9EAA39B720E", -- vise-validate: model-hash maverick
	"0xA71A14DE62ABC578", -- vise-validate: model-hash seasparrow
	"0x1B71D2901009EB57", -- vise-validate: model-hash supervolito
	"0x82DB2B6C2C21A79A", -- vise-validate: model-hash swift
	"0xD1AC77F0E14DBC67", -- vise-validate: model-hash volatus
	"0xA10BB1F7EDA7D841", -- vise-validate: model-hash 216cstreamer
	"0xAFBE251620DAF34D", -- vise-validate: model-hash dodo
	"0xA44599A225B944EE", -- vise-validate: model-hash duster
	"0x01707A893E970344", -- vise-validate: model-hash duster2
	"0xA63BAA8E11CBBCFF", -- vise-validate: model-hash dzy200
	"0x82626DC593D0A997", -- vise-validate: model-hash dzy80
	"0x719E595BD68E4625", -- vise-validate: model-hash jet
	"0xC4B9356855245200", -- vise-validate: model-hash jet2
	"0xF9C61F0E90752BED", -- vise-validate: model-hash mallard
	"0x67A1CBFE0ADDFD54", -- vise-validate: model-hash mammatus
	"0xE083106878133705", -- vise-validate: model-hash nimbus
	"0xA12D0ADFB58E0BC1", -- vise-validate: model-hash shamal
	"0x10880FEC5B245C35", -- vise-validate: model-hash airgator
	"0x56A1339AB42CC155", -- vise-validate: model-hash azure
	"0x0AF5430C4343839E", -- vise-validate: model-hash blade500
	"0xC82C4ABAAC7897A2", -- vise-validate: model-hash bombora
	"0x7929BE798B1D0469", -- vise-validate: model-hash calder
	"0xE8C66FF6F335D9C2", -- vise-validate: model-hash clarion
	"0xEB823EA1DAEE0460", -- vise-validate: model-hash cretacean
	"0x253F459366E7DC59", -- vise-validate: model-hash dibnah
	"0xCA0D7CD291657C2A", -- vise-validate: model-hash dinghy
	"0xC5BD523449A93C6F", -- vise-validate: model-hash flatdeck
	"0x14B868D41CBF2B96", -- vise-validate: model-hash fortune
	"0x743D62FABE07D567", -- vise-validate: model-hash hemming
	"0x3B2B126772B99471", -- vise-validate: model-hash inflatableflamingo
	"0xB65A13C589DAA389", -- vise-validate: model-hash inflatabletowring
	"0x590417B30B283C70", -- vise-validate: model-hash kayak
	"0x4788466D317AC90C", -- vise-validate: model-hash lurepredator
	"0xBACEFD457E065833", -- vise-validate: model-hash marquis
	"0x32C29D59D28ACF7A", -- vise-validate: model-hash nepa
	"0x786497C08FD081F8", -- vise-validate: model-hash pontoon
	"0x9B5FFA9D722EF2D7", -- vise-validate: model-hash rhode
	"0x00408EADCA42BEF4", -- vise-validate: model-hash seacab
	"0x1D607A69053F1E1D", -- vise-validate: model-hash seaenchantress
	"0x22E9AE3CD4DC5EFF", -- vise-validate: model-hash seashark
	"0x5C11A6E01395A464", -- vise-validate: model-hash sedna
	"0x59428F74A4FF74E6", -- vise-validate: model-hash shasa
	"0xAF87F68524660D3C", -- vise-validate: model-hash skivvy
	"0xEED924E131E0F119", -- vise-validate: model-hash speeder700gt
	"0x1894B0C683E7E218", -- vise-validate: model-hash squalo
	"0xFA7E8F53297907DC", -- vise-validate: model-hash tao
	"0x132AA45AE110FEDB", -- vise-validate: model-hash torlan
	"0x13BE53D008CE965F", -- vise-validate: model-hash yakuruna
	"0xF5CCDB992CA0BFD0", -- vise-validate: model-hash airtug
	"0x36A5593334CF0B3A", -- vise-validate: model-hash baletrailer
	"0xB1AABBE379E6C06B", -- vise-validate: model-hash benson
	"0xDDEF8843112B2F92", -- vise-validate: model-hash biff
	"0xDB4399E43A1C19DE", -- vise-validate: model-hash bulldozer
	"0x7859CDC26928CE2D", -- vise-validate: model-hash caddy
	"0xB961DE72C18EDF77", -- vise-validate: model-hash caddy2
	"0xF93024C990FA5BEE", -- vise-validate: model-hash crane
	"0xC5D7B9CD1CA9D5DE", -- vise-validate: model-hash digger
	"0x14A504B2366C4081", -- vise-validate: model-hash dump
	"0x1E24E10BAA8F013A", -- vise-validate: model-hash forklift
	"0xEF09B242B682B9A9", -- vise-validate: model-hash furrowtc2350
	"0xB59FFDA014CF5C1A", -- vise-validate: model-hash golfcarthotrod
	"0xE629C6719A92536F", -- vise-validate: model-hash graintrailer
	"0xA3BA78A119B73731", -- vise-validate: model-hash guardiantx2
	"0xA2D98D0BFF75BABB", -- vise-validate: model-hash hauler
	"0x585D8E38D55ED8B4", -- vise-validate: model-hash iota
	"0x449A8943A9DA8B26", -- vise-validate: model-hash mb210
	"0xF3482F1C2BBA4F6F", -- vise-validate: model-hash muckspreader
	"0x2E5F37F8732E594F", -- vise-validate: model-hash mule
	"0xD9DFB2A33DCC6CD0", -- vise-validate: model-hash packer
	"0xEFA16C1FC306C197", -- vise-validate: model-hash phantom3
	"0x61E7A0A5901B7F5C", -- vise-validate: model-hash ripley
	"0xA8E5B3B75595F855", -- vise-validate: model-hash rubble
	"0x87B4C6DC5B0F23AE", -- vise-validate: model-hash sprayer
	"0x93081C85322F5E40", -- vise-validate: model-hash spreader
	"0xE335F1738A073FEB", -- vise-validate: model-hash telehandler
	"0x81641535832FBD74", -- vise-validate: model-hash tiptruck
	"0x3F0D910B190DB6FC", -- vise-validate: model-hash towtruck
	"0x384976E3228FB145", -- vise-validate: model-hash tractor2
	"0xEEBAE6AD3830E800", -- vise-validate: model-hash airbus
	"0xEFBDE46D13A6E565", -- vise-validate: model-hash boxville
	"0x6D2E53BDC0867BE1", -- vise-validate: model-hash burrito
	"0x684A6B97B6B0AC27", -- vise-validate: model-hash bus2
	"0x04183F18C5BB63B7", -- vise-validate: model-hash bus2_dmg
	"0x8B94586263CA99C1", -- vise-validate: model-hash bus2_frag
	"0x49BCB0CD2D5CEE43", -- vise-validate: model-hash coach
	"0x21D5061307A28EDC", -- vise-validate: model-hash journey
	"0xAFB9906D03F76A66", -- vise-validate: model-hash minivan
	"0x071F190F26C024CC", -- vise-validate: model-hash moocher
	"0x8FDCF2BD589C7CA0", -- vise-validate: model-hash rentalbus
	"0xF1F7FF01F23FE089", -- vise-validate: model-hash rumpo
	"0x72B512241F9BB986", -- vise-validate: model-hash shifter
	"0xC38702A78B32861B", -- vise-validate: model-hash shuttle
	"0xFBE64412FD712CE6", -- vise-validate: model-hash speedo
	"0xCECE28CC3ED61D3E", -- vise-validate: model-hash spritz
	"0x17CBD2686317A450", -- vise-validate: model-hash taco
	"0x2559BA9E0E35B891", -- vise-validate: model-hash trotter
	"0xBCAF15C845737BDD", -- vise-validate: model-hash vivanite
	"0x2D3AD15FD56BCBC0", -- vise-validate: model-hash voyager
	"0x9694FFEC76339500", -- vise-validate: model-hash youga2
	"0x96E180FBD7265F71", -- vise-validate: model-hash yougaxl
	"0x36D5B35F2DB4DECF", -- vise-validate: model-hash airmule
	"0x9C1EF98E53D915CF", -- vise-validate: model-hash freight
	"0x9D6CE81487AAFE39", -- vise-validate: model-hash freightcar
	"0x64784D26585B4C19", -- vise-validate: model-hash freightgrain
	"0x1D8B67FC5923E749", -- vise-validate: model-hash freighttrailer
	"0xFC6D3606FCE5C4B4", -- vise-validate: model-hash metromule
	"0x0D9CA116D9C1B64A", -- vise-validate: model-hash metrotrain2
	"0x2E6077A8514A5F6C", -- vise-validate: model-hash quadtrailer
	"0xDDED95FD84DEC483", -- vise-validate: model-hash tankercar
	"0x812159B63354BDF5", -- vise-validate: model-hash traileradvert
	"0x95419D130DB9CFC8", -- vise-validate: model-hash trailerbaggage1
	"0x5206C866C9A12887", -- vise-validate: model-hash trailerbaggage2
	"0xC6046E50D9AAB079", -- vise-validate: model-hash trailerboats1
	"0xB237161F01B3A9AD", -- vise-validate: model-hash trailerboats2
	"0x3D4C96A3B2BD14FE", -- vise-validate: model-hash trailerboats3
	"0x5E5E5958D4AD69D2", -- vise-validate: model-hash trailerboats4
	"0xE9C20F736C4ECA84", -- vise-validate: model-hash trailerboats5
	"0x8AB3B730A31FA764", -- vise-validate: model-hash trailerbox
	"0x1AE7FB9402B19C09", -- vise-validate: model-hash trailercar
	"0xC7D11853C8F8DDBD", -- vise-validate: model-hash trailerfood
	"0x4B07DB8965F39AB4", -- vise-validate: model-hash trailerfuel
	"0x482842F930E9CB85", -- vise-validate: model-hash trailergenerator
	"0x524EE43F28963650", -- vise-validate: model-hash trailergooseneck
	"0xDB8CB92A4CBA3353", -- vise-validate: model-hash trailerjetfuel
	"0x590D9A862B150F3B", -- vise-validate: model-hash trailerlivestock
	"0xDDAEB6DEB3F0CBDA", -- vise-validate: model-hash trailermotorbike
	"0xFE29572E616C25AD", -- vise-validate: model-hash trailers
	"0x7D26ACDBD3BCB481", -- vise-validate: model-hash trailersmall
	"0xFD51227D82ADB62F", -- vise-validate: model-hash trailersmoker
	"0x8FFF5E427EB5B1CE", -- vise-validate: model-hash trailertip
	"0x8970C692A0DAE75C", -- vise-validate: model-hash traileruld1
	"0x15A062E3FD993486", -- vise-validate: model-hash traileruld2
	"0x7B4E1D9F1CB85552", -- vise-validate: model-hash trailerwyman
	"0xB93E52D4DD9036FF", -- vise-validate: model-hash train
	"0x2B33B0680B745963", -- vise-validate: model-hash traincar2
}

-- ---- The game's own goods ---------------------------------------------------------------------
-- A package you take also goes into the game's inventory (weed and pills), and stays there when the
-- shoulder bag comes off: goods in a bag you don't have. So the stacks you own are noted when a match
-- starts, and what came on top since then is removed together with the bag, one pack at a time
-- (WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID: despite its name it takes one of any item, exe 0x4AA4F90;
-- INVENTORY::_REMOVE_INVENTORY_ITEM_BY_GUID refuses all but weapons). What you had before stays.
-- Record layout and inventory walk after Kerosene (ACDevkit, MIT): +0x00 GUID, +0x10 item,
-- +0x14 parent GUID, +0x30 quantity, +0x38 children.
X.GOODS = { [0xBEFB879F] = "WEED", [0x8F9D8CFA] = "PILLS" }
X.BOXES = { [0x970D49AE] = true, [0x8C703474] = true } -- the inventory containers the packs lie in
X.BODY = 0xADD53A2D -- what you carry on you: the shoulder bag's container appears here at the first pickup
X.goods = { boxes = {} :: { string }, inv = 0, queue = {} :: { string }, job = nil :: any, known = nil :: any, total0 = 0 }
function X.goods_do(what: string) -- "note" at match start, "clean" with the bag, "look" only reads
	table.insert(X.goods.queue, what)
end
function X.goods_tick(N: any, player_ped: any, dbg: any)
	local G = X.goods
	local function get(inv: number, guid: string): buffer?
		local g, rec = buffer.create(32), buffer.create(128)
		buffer.writestring(g, 0, guid)
		local ok, got = N("INVENTORY::INVENTORY_GET_INVENTORY_ITEM", "i32,buf,buf,b->b", inv, g, rec, false)
		return if ok and got == true then rec else nil
	end
	local job = G.job
	if job == nil then
		if G.again ~= nil then
			G.again.wait -= 1
			if G.again.wait > 0 then
				return
			end
			G.pass = G.again.pass
			table.insert(G.queue, 1, G.again.what)
			G.again = nil
		end
		if #G.queue == 0 then
			return
		end
		local what = table.remove(G.queue, 1) :: string
		if what == "note" then -- only now: a clean of the last match may have been waiting in front
			G.known = nil
		end
		local me = player_ped()
		local ok, inv = N("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", me)
		if me == nil or not ok or type(inv) ~= "number" or inv == 0 or inv == -1 then
			dbg("goods " .. what .. ": no inventory to read")
			return
		end
		local g = buffer.create(32)
		local okw, gotw = N("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID", "i32,buf,u32,u32,buf->b", inv, buffer.create(32), 0x350BCC77, 0x3DABBFA7, g)
		if not okw or gotw ~= true then
			dbg("goods " .. what .. ": inventory root not found")
			return
		end
		local root = buffer.readstring(g, 0, 16)
		for _ = 1, 16 do
			local rec = get(inv, root)
			local up = if rec ~= nil then buffer.readstring(rec, 0x14, 16) else string.rep("\0", 16)
			if up == string.rep("\0", 16) then
				break
			end
			root = up
		end
		local rec = get(inv, root)
		if rec == nil then
			dbg("goods " .. what .. ": inventory root not readable")
			return
		end
		G.job = { what = what, inv = inv, stack = { { g = root, item = buffer.readu32(rec, 0x10), kids = buffer.readu32(rec, 0x38), i = 0 } }, found = {}, boxes = {}, seen = 0, drop = nil, asked = 0, beat = false, pass = G.pass or 1, only = nil :: number?, keep = 0 }
		if string.sub(what, 1, 5) == "back " then -- "back ITEM KEEP": the special item you were lent (thraxa_loadout.luau)
			G.job.only, G.job.keep = tonumber(string.sub(what, 6, 13), 16), tonumber(string.sub(what, 15)) or 0
		end
		G.pass = nil
		return
	end
	if job.drop ~= nil then -- one pack every other tick
		job.beat = not job.beat
		if job.beat then
			return
		end
		local r: any = job.drop[1]
		local me = player_ped()
		if r == nil or me == nil then
			dbg(string.format("goods: asked the game to remove %d pack(s) from the match", job.asked))
			G.job = nil
			if job.asked > 0 and job.pass < 3 then -- look again: anything left is asked for once more
				G.again = { wait = 150, pass = job.pass + 1, what = job.what }
			end
			return
		end
		local g = buffer.create(32)
		buffer.writestring(g, 0, r.g)
		N("WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID", "h,buf,u32->i32", me, g, 0x8F86DE4F)
		job.asked += 1
		r.n -= 1
		if r.n <= 0 then
			table.remove(job.drop, 1)
		end
		return
	end
	local budget = 150
	while budget > 0 and #job.stack > 0 do
		local top = job.stack[#job.stack]
		if top.i >= top.kids then
			table.remove(job.stack)
		else
			budget -= 1
			job.seen += 1
			local g, rec = buffer.create(32), buffer.create(128)
			buffer.writestring(g, 0, top.g)
			local ok, got = N("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD", "i32,buf,i32,buf->b", job.inv, g, top.i, rec)
			top.i += 1
			if ok and got == true then
				local item, kids = buffer.readu32(rec, 0x10), buffer.readu32(rec, 0x38)
				local guid = buffer.readstring(rec, 0, 16)
				if (if job.only ~= nil then item == job.only else X.GOODS[item] ~= nil) then
					table.insert(job.found, { g = guid, item = item, n = buffer.readu32(rec, 0x30), under = top.item, slot = buffer.readu32(rec, 0x24) })
				end
				if item == X.BODY then
					table.insert(job.boxes, guid)
				end
				if kids > 0 and kids < 20000 and #job.stack < 9 and item ~= 0x350BCC77 then -- not the wardrobe: thousands of clothes
					table.insert(job.stack, { g = guid, item = item, kids = kids, i = 0 })
				end
			end
		end
	end
	if #job.stack > 0 then
		if job.seen > 40000 then
			dbg("goods " .. job.what .. ": inventory too large, stopped; nothing removed")
			G.job = nil
		end
		return
	end
	G.boxes, G.inv = job.boxes, job.inv
	local total = 0
	for _, r in job.found do
		total += r.n
		dbg(string.format("goods %s: %d %s under %08X slot %08X%s", job.what, r.n, X.GOODS[r.item] or string.format("%08X", r.item), r.under, r.slot,
			if G.known ~= nil and G.known[r.g] == nil then " (new since the match began)" else ""))
	end
	dbg(string.format("goods %s: %d stack(s), %d in all, %d records read", job.what, #job.found, total, job.seen))
	if job.what == "note" then
		G.known, G.total0 = {}, total
		for _, r in job.found do
			G.known[r.g] = r.n
		end
		X.count.taken, X.count.asked = 0, nil
	elseif job.what == "clean" and G.known ~= nil then
		local spare = total - G.total0 -- never more than the match brought
		job.drop = {}
		for _, r in job.found do
			local extra = math.min(r.n - (G.known[r.g] or 0), spare)
			if extra > 0 then
				spare -= extra
				table.insert(job.drop, { g = r.g, item = r.item, n = extra })
			end
		end
		return
	elseif job.only ~= nil then
		if total > job.keep then -- one at most: one was lent
			job.drop = { { g = job.found[#job.found].g, item = job.only, n = 1 } }
			return
		end
		G.backDone = job.only
	elseif string.sub(job.what, 1, 5) == "drop " then -- development: "drop ITEM UNDER COUNT" clears exactly that stack
		local hit = {}
		for _, r in job.found do
			if job.what == string.format("drop %08X %08X %d", r.item, r.under, r.n) then
				table.insert(hit, r)
			end
		end
		if #hit == 1 then
			job.pass = 3
			job.drop = { { g = hit[1].g, item = hit[1].item, n = hit[1].n } }
			return
		end
		dbg(string.format("goods %s: %d stacks fit, nothing removed", job.what, #hit))
	end
	G.job = nil
end

-- ---- The bag counter --------------------------------------------------------------------------
-- The game prices weed at $600 and pills at $1,050 and no script can change that, so (the user's
-- choice, 2026-12-22) its bag row is covered by this one, on a dark plate in the same place:
-- every package adds ITEM_VALUE, the ring fills up to BAG_MAX, a second bag gets a ring of its own.
-- The packs stay in the game's bag until the round ends, so the game itself fills it and pulls out the second one.
-- The digits are our own drawing: each is a list of x, y, width, height on a grid 12 high.
X.DIGITS = {
	["0"] = { w = 8, up = 0, 1, 0, 6, 1, 0, 1, 8, 1, 0, 2, 3, 8, 5, 2, 3, 8, 0, 10, 8, 1, 1, 11, 6, 1 },
	["1"] = { w = 7, up = 0, 2, 0, 3, 1, 1, 1, 4, 1, 0, 2, 5, 1, 2, 3, 3, 6, 0, 9, 7, 3 },
	["2"] = { w = 8, up = 0, 1, 0, 6, 1, 0, 1, 8, 1, 0, 2, 3, 2, 5, 2, 3, 3, 4, 5, 4, 1, 2, 6, 5, 1, 1, 7, 5, 1, 0, 8, 4, 1, 0, 9, 3, 1, 5, 9, 3, 1, 0, 10, 8, 2 },
	["3"] = { w = 8, up = 0, 1, 0, 6, 1, 0, 1, 8, 1, 0, 2, 3, 1, 5, 2, 3, 2, 3, 4, 4, 2, 3, 6, 5, 1, 5, 7, 3, 3, 0, 8, 3, 2, 0, 10, 8, 1, 1, 11, 6, 1 },
	["4"] = { w = 8, up = 0, 4, 0, 3, 1, 3, 1, 4, 1, 2, 2, 5, 2, 1, 4, 2, 1, 4, 4, 3, 3, 0, 5, 3, 1, 0, 6, 2, 1, 0, 7, 8, 2, 4, 9, 3, 1, 3, 10, 5, 2 },
	["5"] = { w = 8, up = 0, 0, 0, 8, 2, 0, 2, 3, 2, 5, 2, 3, 1, 0, 4, 7, 1, 0, 5, 8, 1, 0, 6, 3, 1, 5, 6, 3, 4, 0, 8, 3, 2, 0, 10, 8, 1, 1, 11, 6, 1 },
	["6"] = { w = 8, up = 0, 1, 0, 6, 1, 0, 1, 8, 1, 0, 2, 3, 2, 5, 2, 3, 1, 0, 4, 7, 1, 0, 5, 8, 1, 0, 6, 3, 4, 5, 6, 3, 4, 0, 10, 8, 1, 1, 11, 6, 1 },
	["7"] = { w = 8, up = 0, 0, 0, 8, 2, 0, 2, 3, 1, 5, 2, 3, 2, 4, 4, 3, 2, 3, 6, 3, 2, 2, 8, 3, 2, 1, 10, 5, 2 },
	["8"] = { w = 8, up = 0, 1, 0, 6, 1, 0, 1, 8, 1, 0, 2, 3, 2, 5, 2, 3, 2, 1, 4, 6, 2, 0, 6, 8, 1, 0, 7, 3, 3, 5, 7, 3, 3, 0, 10, 8, 1, 1, 11, 6, 1 },
	["9"] = { w = 8, up = 0, 1, 0, 6, 1, 0, 1, 8, 1, 0, 2, 3, 4, 5, 2, 3, 4, 0, 6, 8, 1, 1, 7, 7, 1, 5, 8, 3, 2, 0, 9, 3, 1, 0, 10, 8, 1, 1, 11, 6, 1 },
	["$"] = { w = 8, up = 1, 3, 0, 2, 1, 1, 1, 6, 1, 0, 2, 8, 1, 0, 3, 3, 1, 5, 3, 3, 1, 0, 4, 4, 1, 0, 5, 7, 1, 1, 6, 7, 1, 4, 7, 4, 1, 0, 8, 3, 2, 5, 8, 3, 2, 0, 10, 8, 1, 1, 11, 6, 1, 3, 12, 2, 1 },
	[","] = { w = 4, up = 0, 1, 9, 3, 3, 1, 12, 2, 1, 1, 13, 1, 1 },
} :: { [string]: any }
X.gunOut = true -- a gun in your hand (X.count_tick)
X.bagText = "" -- what the counter shows now (self-test)
function X.bag_draw(fills: { number }, total: number, max: number)
	local ui: any = vise.ui
	X.bagText = ""
	if #fills == 0 then
		return
	end
	local okv, gw0: any, gh0: any = pcall(ui.viewport_size)
	local vw: number, vh: number = 1920, 1080
	if okv and type(gw0) == "number" and type(gh0) == "number" and gh0 >= 100 then
		vw, vh = gw0, gh0
	end
	local text: string = "$" .. string.reverse((string.gsub(string.reverse(string.format("%d", total)), "(%d%d%d)", "%1,")))
	text = string.gsub(text, "^%$,", "$")
	X.bagText = text
	local k = vh / 1080
	local u = 2 * k
	local wide = 0
	for c in string.gmatch(text, ".") do
		wide += X.DIGITS[c].w + 1
	end
	-- The game's row is the second one, under the gun, and the first one with no gun in your hand. With Tab
	-- held the game puts your two wallets there and the bag third.
	local okt, tab = pcall((vise :: any).input.is_key_down, 9)
	local cy = (if okt and tab == true then 216 elseif X.gunOut then 140 else 45) * k
	local cx = vw - 48 * k
	local left = cx - 38 * k * #fills + 12 * k - wide * u
	ui.draw_rect(left - 8 * k, cy - 19 * k, cx + 20 * k - left + 8 * k, 38 * k, 0.03, 0.04, 0.05, 0.96, 10 * k)
	for i = #fills, 1, -1 do -- the bag you are filling on the right, a full one on its left
		ui.draw_rect(cx - 17 * k, cy - 17 * k, 34 * k, 34 * k, 0.04, 0.09, 0.10, 0.85, 17 * k)
		local part = math.clamp(fills[i] / max, 0, 1)
		for s = 0, 39 do
			local p, q = s / 40 * 2 * math.pi, (s + 1.25) / 40 * 2 * math.pi
			local on = (s + 0.5) / 40 <= part
			ui.draw_line(cx + 15 * k * math.sin(p), cy - 15 * k * math.cos(p), cx + 15 * k * math.sin(q), cy - 15 * k * math.cos(q),
				if on then 0.17 else 0.13, if on then 0.93 else 0.27, if on then 0.85 else 0.28, 1, 3 * k)
		end
		ui.draw_rect(cx - 7 * k, cy - 2 * k, 14 * k, 8 * k, 0.17, 0.93, 0.85, 1, 2 * k) -- the bag and its handle
		ui.draw_line(cx - 4 * k, cy - 2 * k, cx - 3 * k, cy - 6 * k, 0.17, 0.93, 0.85, 1, 2 * k)
		ui.draw_line(cx - 3 * k, cy - 6 * k, cx + 3 * k, cy - 6 * k, 0.17, 0.93, 0.85, 1, 2 * k)
		ui.draw_line(cx + 3 * k, cy - 6 * k, cx + 4 * k, cy - 2 * k, 0.17, 0.93, 0.85, 1, 2 * k)
		cx -= 38 * k
	end
	for pass = 1, 2 do -- a dark edge first, then the white digits
		local x = cx + 12 * k - wide * u
		for c in string.gmatch(text, ".") do
			local g = X.DIGITS[c]
			local top = cy - (6 + g.up) * u
			for n = 1, #g, 4 do
				local gx, gy, gw, gh = x + g[n] * u, top + g[n + 1] * u, g[n + 2] * u, g[n + 3] * u
				if pass == 1 then
					ui.draw_rect(gx - k, gy - k, gw + 2 * k, gh + 2 * k, 0, 0, 0, 0.8, 0)
				else
					ui.draw_rect(gx, gy, gw, gh, 1, 1, 1, 1, 0)
				end
			end
			x += (g.w + 1) * u
		end
	end
end

-- The game's own "+ $600" at the right edge comes about a second after a pickup and stays 4 seconds:
-- covered by a plate of the same size with what the package is worth in this mode.
X.DIGITS["+"] = { w = 8, up = 0, 3, 3, 2, 8, 0, 6, 8, 2 }
X.POP = { from = 0.8, to = 6.0 }
X.takes = {} :: { number } -- when you took your last packages
function X.pop_draw(now: number, value: number)
	local first, last = nil, 0.0
	for i = #X.takes, 1, -1 do
		if now - X.takes[i] > X.POP.to or now < X.takes[i] then
			table.remove(X.takes, i)
		else
			first, last = X.takes[i], math.max(last, X.takes[i])
		end
	end
	if first == nil or now - first < X.POP.from then
		return
	end
	local ui: any = vise.ui
	local ok, vw: any, vh: any = pcall(ui.viewport_size)
	if not ok or type(vw) ~= "number" or type(vh) ~= "number" or vh < 100 then
		vw, vh = 1920, 1080
	end
	local k = vh / 1080
	local u, x = 2 * k, vw - 150 * k
	ui.draw_rect(vw - 195 * k, 406 * k, 180 * k, 46 * k, 0.03, 0.04, 0.05, 0.96, 10 * k)
	for c in string.gmatch("+$" .. string.format("%d,%03d", value // 1000, value % 1000), ".") do
		local g = X.DIGITS[c]
		for n = 1, #g, 4 do
			ui.draw_rect(x + g[n] * u, 416 * k + (g[n + 1] - g.up) * u, g[n + 2] * u, g[n + 3] * u, 1, 1, 1, 1, 0)
		end
		x += (g.w + 1) * u
	end
end
-- Every real press of F by the goods and what came of it (a press that does nothing shows in the log).
X.fDown = false
X.fAt = nil :: any
function X.f_watch(S: any, may: boolean, up: number)
	local f = vise.input.is_down("F")
	if f ~= X.fDown then
		X.fDown = f
		if f and up > 0 then
			X.fAt = { t = S.clock, n = S.promptsMade, may = may, up = up, since = S.clock - S.cash.takeT, held = 0.0 }
		elseif X.fAt ~= nil and X.fAt.held == 0.0 then
			X.fAt.held = S.clock - X.fAt.t
		end
	end
	local a = X.fAt
	if a ~= nil and (S.promptsMade > a.n or S.clock - a.t > 3.5) then
		X.T.dbg(string.format("F by the goods: %s after %.1f s (allowed %s, %d in reach, held %.2f s, last pickup %.1f s before)",
			if S.promptsMade > a.n then "taken" else "NOTHING", S.clock - a.t, tostring(a.may), a.up, a.held, math.min(a.since, 999.0)))
		X.fAt = nil
	end
end

-- Hotkeys: thraxa_keys.luau (Icons.keys). A text names one as {save}; what draws it calls Icons.keys.text.
-- ---- Your side: guard, raider or police, chosen before a match (guards and raiders still swap every round) ----
X.lootBlips = {} :: { [any]: number } -- loot spot -> its marker
X.SIDES = { "raider", "guard", "police" }
X.SEAT = { raider = { "B", 1 }, guard = { "A", 1 }, police = { "P", 5 } } :: { [string]: { any } } -- the police one has car 3 to themself
X.side = "raider"
X.forced = false -- the tests always play the raider
do
	local ok, kept = pcall(vise.storage.get, "thraxa_side")
	if ok and type(kept) == "string" and X.SEAT[kept] ~= nil then
		X.side = kept
	end
end
function X.my_side(): string -- without police in the match, police players are raiders
	return if X.side == "police" and X.T ~= nil and X.T.Icons.set.want("police") == false then "raider" else X.side
end
function X.side_next(dir: number?)
	local n = if X.T ~= nil and X.T.Icons.set.want("police") == false then 2 else #X.SIDES
	X.side = X.SIDES[((table.find(X.SIDES, X.my_side()) or 1) - 1 + (dir or 1)) % n + 1]
	pcall(vise.storage.set, "thraxa_side", X.side)
end
function X.title(): string
	return string.format("PROJECT THRAXA — {menu} menu | YOUR SIDE: %s ({side} changes it) | {start} start | {stop} end round (hold: end match) | {hud} hide this", string.upper(X.my_side()))
end
function X.is_you(team: string, i: number): boolean
	local seat = X.SEAT[if X.forced or X.T.S.lootTest then "raider" else X.my_side()]
	return seat[1] == team and seat[2] == i
end
-- As police you wait outside until the call comes, then you sit in your own police car, far out.
X.myCar = nil :: any -- your police car until it stands on the road: { h, x, y, z, hd, t, at }
X.rush = false -- side test: no waiting for the call
function X.police_wait(T: any)
	local S, me, b = T.S, T.player_ped(), T.me_bot()
	local c = X.myCar
	if c ~= nil and S.clock >= c.at then -- made a kilometre off, before the road there was loaded
		c.at = S.clock + 0.3
		local gz, hit = T.WorldNav.resolve_ground_z(c.x, c.y, c.z, c.z, { probe_offsets = { 6.0, 12.0, 25.0 }, fallback_heights = {}, use_approx_fallback = false })
		if hit and c.hits == 0 then -- police cars an older match left on the spot: back to the pool
			local mine = { [c.h] = true }
			for _, h in S.policeCars do
				mine[h] = true
			end
			for i = 0, 12 do
				local r, a = if i == 0 then 0.0 elseif i < 7 then 3.0 else 6.0, i * math.pi / 3
				for _, flag in T.V_FLAGS do
					local ok, v = T.Icons.closest_vehicle(c.x + r * math.cos(a), c.y + r * math.sin(a), gz + 0.5, 3.5, T.MODEL_POLICE_CAR, flag)
					if ok and T.valid(v) and not mine[v] then
						mine[v] = true
						T.dbg("a police car left on your spot: " .. (if T.return_vehicle(v) then "put away" else "stays"))
					end
				end
			end
		end
		if hit then
			T.Icons.on_wheels(c.h, c.x, c.y, gz + 1.0, c.hd)
			c.hits += 1
			T.dbg(string.format("your police car: on the road at %.1f (it was made at %.1f)", gz, c.z))
		end
		if c.hits >= 2 or S.clock > c.t then
			T.N("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", c.h, false)
			X.myCar = nil
		end
	end
	if me == nil or b == nil or b.team ~= "P" or b.handle ~= nil or b.dead then
		return
	end
	if S.state == "active" and S.setupLeft <= 0 and not S.firstHit then
		if X.rush then
			S.policeTimer = T.CFG.POLICE_DELAY - 2.0
		end
		S.firstHit = true -- with you on the police side the clock starts when the prep is over
		T.dbg("first hit: none needed, you are police")
	end
	if X.rush and S.state == "active" and S.setupLeft > 1.0 then
		S.setupLeft = 1.0
	end
	local x, y, z = T.coords(me)
	local m, w = T.CFG.MOTEL, X.waitAt
	if x ~= nil and w ~= nil and not S.dispatchStarted and T.dist2d(x, y, m.x, m.y) > 350.0 then
		if not X.prep.outside(nil, true, nil, "wait") then
			return
		end
		if T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
			T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, false)
		end
		T.set_ped_pos(me, w.x, w.y, w.z)
		return
	end
	if x ~= nil and T.in_building(x, y, z) and X.prep.outside(nil, true, nil, "waitin") then
		local ox, oy = T.outside_point(x, y)
		T.set_ped_pos(me, ox, oy, T.bldg_ground_z() + 0.5)
		pcall(vise.subtitle.show, "Police wait outside until the call comes", 2500)
	end
end
-- ---- Ordering an attack -------------------------------------------------------------------------
-- Against you the game's own combat task works. Bot against bot it does not (tested 2026-12-22, 11
-- ways): the game never takes another bot as the target, and drops the damage of one bot's bullets on
-- another. So there a bot gets the "walk to X while aiming at Y" task with the shoot flag (0x2, and
-- 0x40 = the firing pattern counts), and each shot it fires is rolled here for a hit.
X.handsOff = {} :: { [string]: boolean } -- bots a test drives itself
X.duels = {} :: { [string]: any } -- [bot] = { o = target, see, seeT, shotT, near }
X.HIT = { [0x5875B5DC] = 24, [0x9B877501] = 20, [0x298D4E30] = 28 } :: { [number]: number } -- damage of one hit
X.duelLog = { shots = 0, hits = 0, kills = 0 }
local FULL_AUTO = 0xC6EE6B4C
local function sees(T: any, h: string, o: string): boolean
	local ok, los = T.N("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,i32->b", h, o, 17)
	return ok and los == true
end
local SIGHT_RANGE = 60.0 -- bots only engage enemies they can actually see within this range
local CLOSE_RANGE = 20.0 -- ...or hear/feel this close
function X.nearest_enemy(T: any, role: string, h: string): string?
	if T.Icons.set ~= nil and T.Icons.set.passive() then
		return nil -- practice: bots do not fight
	end
	local x, y, z = T.coords(h)
	if x == nil then
		return nil
	end
	-- Police outside the building only stop for an enemy they see close by: they go in after the rest
	-- (with the full range they stopped and started 40 m out and hardly ever got in).
	local out = role == "police" and not T.in_building(x, y, z)
	local hear = if role ~= "police" then CLOSE_RANGE elseif out then 8.0 else 50.0
	local best, bestD = nil, if out then 25.0 else SIGHT_RANGE
	local seen, seenD = nil, bestD -- an enemy in sight goes before a nearer one behind a wall or on another floor
	for _, o in T.S.bots do
		local oh = o.handle
		if T.bot_role(o) ~= role and not o.dead and not o.down and not o.escaped and oh ~= nil and T.valid(oh) then
			local ox, oy, oz = T.coords(oh)
			if ox ~= nil then
				local d = T.dist2d(x, y, ox, oy)
				if d < seenD and sees(T, h, oh) then
					seen, seenD = oh, d
				end
				local far = d + math.max(math.abs(z - oz) - 1.5, 0.0) * 4.0
				if d < hear and far < bestD then
					best, bestD = oh, far
				end
			end
		end
	end
	return seen or best
end

local function duel_order(T: any, h: string, d: any)
	-- The order ends once the bot is where it was sent. In sight: a new spot 2-3 m off every 2 s,
	-- shooting on the way (closer first when far off); out of sight: walk until the target is seen.
	d.orderT = T.S.clock
	local x, y, z = T.coords(h)
	local a, c, e = T.coords(d.o)
	if d.see and x ~= nil and a ~= nil then
		local far = math.max(T.dist2d(x, y, a, c), 0.1)
		local ux, uy = (a - x) / far, (c - y) / far
		local side = if math.random() < 0.5 then -1 else 1
		local fwd = if far > 14.0 and d.role ~= "guard" then 3.0 elseif far < 4.0 then -1.5 else math.random() - 0.5
		local gx, gy = x + ux * fwd - uy * side * 2.2, y + uy * fwd + ux * side * 2.2
		if T.in_building(x, y, z) and not T.in_building(gx, gy, z) then -- not out of the building
			gx, gy = x + ux * fwd + uy * side * 2.2, y + uy * fwd - ux * side * 2.2
		end
		T.N("TASK::TASK_GO_TO_COORD_WHILE_AIMING_AT_ENTITY", "h,v3,h,f32,f32,i32,i32,u32,h->", h, gx, gy, z, d.o, 1.0, 0.3, 0, 0x42, FULL_AUTO, string.rep("\0", 16))
	elseif x ~= nil and a ~= nil and math.abs(z - e) > 1.8 then
		-- Another floor: the aiming walk only counts metres sideways, so it stopped right under or over
		-- the target. This one takes the stairs. Guards mostly hold their floor (or the two would swap).
		if d.role ~= "guard" or math.random() < 0.3 then
			T.N("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", h, a, c, e - 1.0, if d.role == "guard" then 1.0 else 2.0, string.rep("\0", 16), false, 0, -1.0)
		end
	else
		T.N("TASK::TASK_GO_TO_ENTITY_WHILE_AIMING_AT_ENTITY", "h,h,h,f32,f32,i32,i32,u32->", h, d.o, d.o, if d.role == "guard" then 1.0 else 2.0, 1.5, 0, 0x0, FULL_AUTO)
	end
	T.N("PED::SET_PED_KEEP_TASK", "h,b->", h, true)
end
-- Where bots have stood in the building: known good places. A raider or officer who has got nowhere for
-- 12 s with the enemy on another floor (no way up for bots there) is put on one of them near that
-- enemy, never while you can see it.
X.crumbs = {} :: { { number } }
X.stuck = {} :: { [string]: any }
X.lifts = 0
function X.crumb(x: number, y: number, z: number)
	for _, c in X.crumbs do
		if math.abs(c[3] - z) < 1.0 and (c[1] - x) ^ 2 + (c[2] - y) ^ 2 < 4.0 then
			return
		end
	end
	if #X.crumbs < 160 then
		table.insert(X.crumbs, { x, y, z })
	end
end
function X.unstick(T: any, h: string, o: string)
	local x, y, z = T.coords(h)
	local a, c, e = T.coords(o)
	if x == nil or a == nil then
		return
	end
	local now = T.S.clock
	local k = X.stuck[h]
	if k == nil or math.abs(z - e) <= 1.8 or math.abs(k.z - z) > 1.5 or T.dist2d(x, y, k.x, k.y) > 3.0 or now - k.seen > 3.0 then
		X.stuck[h] = { x = x, y = y, z = z, t = now, seen = now }
		return
	end
	k.seen = now
	local me = T.player_ped()
	if now - k.t < 12.0 or not T.in_building(x, y, z) or (me ~= nil and sees(T, me, h)) then
		return
	end
	local px, py, pz = nil, 0.0, 0.0
	if me ~= nil then
		px, py, pz = T.coords(me)
	end
	local best, bestD = nil, 25.0
	for _, q in X.crumbs do
		local far = T.dist2d(q[1], q[2], a, c)
		if math.abs(q[3] - e) < 0.8 and far > 5.0 and far < bestD and (px == nil or T.dist2d(q[1], q[2], px, py) > 12.0 or math.abs(q[3] - pz) > 2.0) then
			best, bestD = q, far
		end
	end
	k.t = now
	if best ~= nil then
		X.lifts += 1
		T.set_ped_pos(h, best[1], best[2], best[3] + 0.1)
		X.stuck[h] = nil
		T.dbg(string.format("a bot stuck a floor away from its enemy: put on that floor, %.0f m from them", bestD))
	end
end
-- Nobody to fight near a raider or officer in the building: off to the nearest enemy left, whatever the floor.
X.hunts = {} :: { [string]: any } -- [bot] = { o, t, x, y, z }
function X.hunt(T: any, h: string, role: string): boolean
	local x, y, z = T.coords(h)
	if x == nil or not T.in_building(x, y, z) then
		return false
	end
	local now = T.S.clock
	local k = X.hunts[h]
	if k ~= nil and T.valid(k.o) then
		X.unstick(T, h, k.o)
		if now - k.t < 5.0 then
			return true
		end
	end
	local best, bestD = nil, 200.0
	for _, o in T.S.bots do
		local oh = o.handle
		if oh ~= nil and T.bot_role(o) ~= role and T.bot_role(o) ~= "police" and not o.dead and not o.down and not o.escaped and T.valid(oh) then
			local a, c, e = T.coords(oh)
			if a ~= nil then
				local far = T.dist2d(x, y, a, c) + math.abs(z - e) * 3.0
				if far < bestD then
					best, bestD = oh, far
				end
			end
		end
	end
	if best == nil then
		X.hunts[h] = nil
		return false
	end
	local a, c, e = T.coords(best)
	if a ~= nil then
		X.hunts[h] = { o = best, t = now }
		T.N("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", h, a, c, e - 1.0, 2.0, string.rep("\0", 16), false, 0, -1.0)
	end
	return true
end
function X.attack(T: any, h: string, target: string)
	if target == T.player_ped() then
		X.duels[h] = nil
		T.N("PED::REGISTER_TARGET", "h,h,b->", h, target, true)
		T.N("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", h, target, 0, 0, 0, 0)
		T.N("PED::SET_PED_KEEP_TASK", "h,b->", h, true)
		return
	end
	local role = "raider"
	for _, b in T.S.bots do
		if b.handle == h then
			role = T.bot_role(b)
		end
	end
	local d = { o = target, role = role, see = sees(T, h, target), seeT = T.S.clock, shotT = 0.0, orderT = 0.0, t0 = T.S.clock }
	X.duels[h] = d
	duel_order(T, h, d)
end
function X.keep(T: any, h: string, target: string): boolean
	local d = X.duels[h]
	return (d ~= nil and d.o == target and d.see and T.S.clock - d.t0 < 5.0 and T.valid(target) and (X.down :: any).is(target) ~= true and not T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", target)) == true
end
X.down = require("thraxa_down") :: any -- knock-downs and revives
X.prep = require("thraxa_prep") :: any -- entry pick, barricades, "Get back!", loot alarm
function X.duel_tick(T: any)
	X.down.tick(T)
	local now = T.S.clock
	for _, b in T.S.bots do
		local h = b.handle
		local d = if h ~= nil then X.duels[h] else nil
		if h == nil or d == nil then
			continue
		end
		if b.dead or b.down or b.target ~= d.o or X.down.is(d.o) or not T.valid(h) or not T.valid(d.o) then
			X.duels[h] = nil
			continue
		end
		if now - d.seeT >= 0.4 then
			d.seeT = now
			local see = sees(T, h, d.o)
			if d.role ~= "guard" and not see then
				X.unstick(T, h, d.o)
			end
			local cx, cy, cz = T.coords(h)
			if cx ~= nil and T.in_building(cx, cy, cz) and not T.ask("PED::IS_PED_RAGDOLL", "h->b", h) then
				X.crumb(cx, cy, cz)
			end
			if (see ~= d.see and now - d.orderT >= 1.0) or now - d.orderT >= (if see then 2.0 else 6.0) then
				d.see = see
				duel_order(T, h, d)
			end
		end
		if d.see and now - d.shotT >= 0.09 and T.ask("PED::IS_PED_SHOOTING", "h->b", h) then
			d.shotT = now
			X.duelLog.shots += 1
			local x, y = T.coords(h)
			local a, c = T.coords(d.o)
			local far = if x ~= nil and a ~= nil then T.dist2d(x, y, a, c) else 99.0
			if math.random() < (if d.role == "police" then 0.40 else 0.34) * math.clamp(1.1 - far / 60.0, 0.2, 1.0) then
				local wb = X.wbuf or buffer.create(16)
				X.wbuf = wb
				local ok, got = T.N("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", h, wb, 0, false)
				local gun = if ok and got == true then buffer.readu32(wb, 0) else 0
				X.duelLog.hits += 1
				if T.Icons.round ~= nil then
					T.Icons.round.hit(h, d.o)
				end
				if not X.down.hit(T, d.o, X.HIT[gun] or 24) then
					T.N("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", d.o, X.HIT[gun] or 24, 0, h, false, gun)
				end
			end
		end
	end
end
-- ---- Police cars ------------------------------------------------------------------------------
X.carLost = {} :: { [number]: number } -- how often car k vanished before it left
X.loseCar = 0 -- side test: this car is taken away once
function X.police_car(T: any, k: number): any -- car k on its mark, ready to drive (nil while the game makes it)
	local S, I = T.S, T.Icons
	local px, py, pz, ph = T.police_car_spot(k)
	local kind = I.POLICE[(k - 1) % #I.POLICE + 1]
	local car = T.get_vehicle("police" .. k, kind.model, px, py, pz, ph)
	if car == nil then
		return nil
	end
	T.N("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", car, kind.preset)
	T.N("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", car, false) -- a kept one may have stood muted at a road block or spike trap
	I.on_wheels(car, px, py, pz, math.rad(ph))
	S.policeCars[k] = car
	I.sirenT[k], I.sirenOn[k], I.redrive[k], I.sirenHeard[k] = nil, nil, nil, nil
	S.carState[k] = { started = false, fallback = false, checkT = 0.0, checkD = 0.0, arrived = false, born = S.clock, arrivedAt = 0.0 }
	return car
end
-- The game took a car away before it left (seen once: just out of storage, a kilometre off): another
-- one, with its officers in it. True while that goes on.
function X.car_back(T: any, k: number, crew: { any }): boolean
	local S = T.S
	local car, st = S.policeCars[k], S.carState[k]
	if st == nil or st.started or #crew == 0 then
		return false
	end
	local gone = car ~= nil and not T.valid(car)
	if X.loseCar == k and car ~= nil and not gone then -- the test: as if it were gone (the game deletes no cars)
		X.loseCar, gone = 0, true
		for _, b in crew do
			T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", b.handle, false, false)
		end
		T.return_vehicle(car)
	end
	if (car ~= nil and not gone) or T.vehicle_failed("police" .. k) then
		return false
	end
	if car ~= nil then
		if (X.carLost[k] or 0) >= 4 then
			return false
		end
		X.carLost[k] = (X.carLost[k] or 0) + 1
		S.policeCars[k] = nil
		T.forget_slot("police" .. k)
		T.dbg(string.format("police car %d vanished before it left: another one", k))
	end
	local new = X.police_car(T, k)
	if new ~= nil then
		for _, b in crew do
			T.N("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", b.handle, new, if b.idx % 2 == 1 then -1 else 0)
		end
	end
	return true
end
X.waitAt = nil :: any -- where you stood when the match began
-- A round or match is over: out of your police car (it goes back to the pool) and back to where you waited.
function X.police_home(T: any)
	local me, b, w = T.player_ped(), T.me_bot(), X.waitAt
	X.myCar = nil
	if me == nil or b == nil or b.team ~= "P" or b.handle == nil or w == nil then
		return
	end
	if T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, false)
	end
	T.set_ped_pos(me, w.x, w.y, w.z)
	T.dbg("you are police: back to where you waited")
end
-- The call: into your car. True once you are placed.
function X.police_go(b: any, car: string?, T: any)
	T.place_player(b)
	local me = T.player_ped()
	if me == nil then
		return
	end
	b.entered = true
	if car ~= nil and T.valid(car) then
		local x, y, z = T.coords(car)
		if x ~= nil then
			T.set_ped_pos(me, x, y, z + 1.0)
		end
		T.N("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 1)
		T.N("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", me, car, -1)
		T.N("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, true)
		local cx, cy, cz, deg = T.police_car_spot(T.car_of(b.idx))
		X.myCar = { h = car, x = cx, y = cy, z = cz, hd = math.rad(deg), t = T.S.clock + 15.0, at = T.S.clock + 1.0, hits = 0 }
	end
	T.S.roundTag = "POLICE: drive to " .. T.Icons.build.place_name()
	pcall(vise.subtitle.show, "The call is in: drive to " .. T.Icons.build.place_name(), 4000)
	T.dbg("you are police: placed" .. (if car ~= nil then " in your car" else " on foot"))
end

-- ---- The second bag: the game's own ----------------------------------------------------------
-- The packs stay in the game's bag during a round, so the game fills it, and with pack BAG_PACKS + 1
-- your character pulls out a second bag and holds it in the left hand. Nothing is attached by the mod.
function X.bags_out(T: any): number -- bags the game shows on you
	local me = T.player_ped()
	local ok, n = T.N("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->i32", me or "0")
	return if me ~= nil and ok and type(n) == "number" then n else 0
end

-- ---- Every pack counts ------------------------------------------------------------------------
-- Now and then the game puts a pack in your inventory while the package on the floor never shows it
-- (not in a hand, not looted, still there: 5 of 21 grabs on 2026-12-22). So the packs you own are
-- compared with the packages booked, and one that was missed is booked and taken off the floor.
X.count = { base = nil :: number?, more = 0.0, less = 0.0, t = 0.0, fixed = 0, said = false, taken = 0, own = 0, asked = nil :: any }
function X.count_tick(dt: number, T: any)
	local C, S, N = X.count, T.S, T.N
	C.t += dt
	if C.t < 0.25 then
		return
	end
	local step = C.t
	C.t = 0.0
	local me, b = T.player_ped(), T.me_bot()
	if me ~= nil then
		local gun = T.ask("WEAPON::IS_PED_ARMED", "h,i32->b", me, 4)
		if gun ~= X.gunOut then
			X.gunOut = gun
			T.dbg("bag row: gun in hand " .. tostring(gun))
		end
	end
	if not S.active or S.state ~= "active" or me == nil or b == nil or b.dead or T.bot_role(b) ~= "raider" then
		C.base, C.more, C.less = nil, 0.0, 0.0
		return
	end
	if #X.goods.boxes == 0 or X.goods.job ~= nil or #X.goods.queue > 0 then -- the inventory is being read or cleaned
		C.base = nil
		return
	end
	local out = X.bags_out(T)
	if out ~= C.out then
		T.dbg(string.format("GAME BAGS: %d on you now (before %d) after package %d, $%d, packs in the inventory %d", out, C.out or 0, S.promptsMade, b.bag, C.own))
		C.out = out
	end
	local packs = {} :: { any } -- every stack of goods in the bags
	local have, each, read = 0, {} :: { [string]: number }, 0 -- (asking for an item's total by its name always answers 0)
	local function kids_of(guid: string, visit: (string, number, number, number) -> ()): boolean
		local g, rec = buffer.create(32), buffer.create(128)
		buffer.writestring(g, 0, guid)
		local ok, got = N("INVENTORY::INVENTORY_GET_INVENTORY_ITEM", "i32,buf,buf,b->b", X.goods.inv, g, rec, false)
		local kids = if ok and got == true then buffer.readu32(rec, 0x38) else -1
		if kids < 0 or kids > 100 then
			return false
		end
		for i = 0, kids - 1 do
			local okc, gotc = N("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD", "i32,buf,i32,buf->b", X.goods.inv, g, i, rec)
			if okc and gotc == true then
				read += 1
				visit(buffer.readstring(rec, 0, 16), buffer.readu32(rec, 0x10), buffer.readu32(rec, 0x30), buffer.readu32(rec, 0x38))
			end
		end
		return true
	end
	for _, body in X.goods.boxes do
		local bags = {} :: { string }
		local fine = kids_of(body, function(guid, item, _, kids)
			if X.BOXES[item] and kids > 0 then
				table.insert(bags, guid)
			end
		end)
		for _, bag in bags do
			fine = kids_of(bag, function(guid, item, n)
				local label = X.GOODS[item]
				if label ~= nil then
					table.insert(packs, { g = guid, n = n, label = label })
					each[label] = (each[label] or 0) + n
					have += n
				end
			end) and fine
		end
		if not fine then
			return -- changed while it was read: next time
		end
	end
	local booked = S.promptsMade + X.past
	C.own = have
	if C.asked ~= nil then -- the pack asked for last time: gone? (counted by its own stack)
		local now = 0
		for _, r in packs do
			if r.g == C.asked.g then
				now = r.n
			end
		end
		if now < C.asked.n then
			C.taken += C.asked.n - now
			if C.each ~= nil then
				C.each[C.asked.label] = math.max(0, (C.each[C.asked.label] or 0) - (C.asked.n - now))
			end
		end
		C.asked = nil
	end
	have += C.taken
	if C.base == nil then
		C.base, C.each = have - booked, each
		if not C.said then
			C.said = true
			T.dbg(string.format("pack count: the game says you carry %d (%d records)", have, read))
		end
		return
	end
	local off = have - booked - C.base
	C.more = if off > 0 then C.more + step else 0.0
	C.less = if off < 0 then C.less + step else 0.0
	if off == 0 then
		C.each = each
	elseif C.less > 4.0 then -- a grab called off half-way (it counts), or packs taken away between rounds
		C.base, C.each, C.less = have - booked, each, 0.0
	elseif C.more > 1.5 then
		C.more = 0.0
		local mx, my, mz = T.coords(me)
		local best, bd, spot = nil, T.CREDIT_RANGE, nil
		for _, sp in S.lootSpots do
			for _, h in sp.props do
				local x, y, z = T.coords(h)
				local label = T.label_of(h)
				if x ~= nil and mx ~= nil and math.abs(z - mz) <= 3.0 and (each[label] or 0) > (C.each[label] or 0) then
					local d = T.dist2d(mx, my, x, y)
					if d < bd then
						best, bd, spot = h, d, sp
					end
				end
			end
		end
		if best == nil then -- goods from somewhere else: not the mode's
			C.base, C.each = have - booked, each
			return
		end
		C.fixed += 1
		T.credit(b, spot, best, "seen in your inventory only")
		if T.valid(best) then
			T.delete_object(best, true)
		end
	end
end

-- ---- Self-looting test (tools/autoloot.sh) ------------------------------------------------------
-- Loots with the game's own pickup: the mod holds the game's pickup control down from the inside
-- (PAD::SET_CONTROL_VALUE_NEXT_FRAME, no key is sent to the window). Finds the control that works,
-- takes packages until the bags are full, tries three more, then ends the match and looks what the
-- game still holds. Only in loot practice, where you are alone.
X.CONTROLS = { { 0xF2BB78BB, "F" } } -- learnt from a real press of F on a package (place 677 in the game's control table)
X.past = 0 -- packages the game took beyond the limit
X.auto = nil :: any
function X.auto_start()
	X.auto = { phase = "wait", t = 0.0, ctl = 1, found = 1, tries = 0, miss = 0, extra = 0, booked = 0, past = 0 }
end
-- Is a safe in the way of a package? There the game offers "plant explosive" on F, which would use up a
-- sticky bomb of the player (2026-12-23), so the test leaves such a package alone.
local SAFES = { "prop_am_rob_safe_reinforced_medium_01a", "prop_am_rob_safe_reinforced_large_01a" }
function X.near_safe(T: any, mx: number, my: number, mz: number, bx: number, by: number): boolean
	for _, name in SAFES do
		for _, mission in { false, true } do
			local ok, h = T.N("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", mx, my, mz, 3.0, vise.mm3_64(name), 0, mission)
			local sx, sy = nil, nil
			if ok and h ~= nil then
				sx, sy = T.coords(h)
			end
			if sx ~= nil and sy ~= nil then
				local turn = math.atan2(sy - my, sx - mx) - math.atan2(by - my, bx - mx)
				if math.abs((turn + math.pi) % (2.0 * math.pi) - math.pi) < 0.9 or T.dist2d(bx, by, sx, sy) < 1.0 then
					return true
				end
			end
		end
	end
	return false
end
function X.auto_tick(dt: number, T: any)
	local A = X.auto
	if A == nil then
		return
	end
	local S, dbg, N = T.S, T.dbg, T.N
	A.t += dt
	if A.phase == "wait" then
		if S.lootPlaced and A.t > 3.0 then
			A.phase, A.t = "aim", 0.0
		elseif A.t > 60.0 then
			dbg("AUTOLOOT DONE: the practice never started")
			X.auto = nil
		end
		return
	end
	if A.phase == "after" then -- the match is over: one look when the clean is through
		if A.t > 6.0 and not A.looked then
			A.looked = true
			X.goods_do("look")
		elseif A.t > 10.0 and X.goods.job == nil and #X.goods.queue == 0 then
			dbg("AUTOLOOT DONE")
			X.auto = nil
		end
		return
	end
	local me = T.player_ped()
	if me == nil or not S.active then
		dbg("AUTOLOOT DONE: stopped, no player or no match")
		X.auto = nil
		return
	end
	if A.phase == "aim" then -- stand by the nearest package, facing it
		local mx, my, mz = T.coords(me)
		local best, bd, bx, by, bz, spot = nil, math.huge, 0.0, 0.0, 0.0, nil
		for _, sp in S.lootSpots do
			for _, h in sp.props do
				local hx, hy, hz = T.coords(h)
				-- about a step away is best: right under your feet the game offers nothing
				local off = if hx ~= nil and mx ~= nil then math.abs(T.dist2d(mx, my, hx, hy) - 0.9) else math.huge
				if off < bd and X.near_safe(T, mx, my, mz, hx, hy) then
					off = math.huge
				end
				if off < bd and not (A.skip or {})[h] then -- (one that would not come twice is left alone)
					best, bd, bx, by, bz, spot = h, off, hx, hy, hz, sp
				end
			end
		end
		if best == nil or spot == nil then
			dbg("AUTOLOOT: no package left")
			A.phase, A.t = "end", 0.0
			return
		end
		if bd > 0.6 and A.moved ~= best then -- out of reach: back to the marked spot
			A.moved = best
			T.set_ped_pos(me, spot.x, spot.y, spot.z)
		end
		pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", me, math.atan2(-(bx - mx), by - my) % (2.0 * math.pi))
		A.now = best
		A.booked, A.past, A.dist, A.dz = S.promptsMade, X.past, T.dist2d(mx, my, bx, by), bz - mz
		A.at, A.last, A.sx, A.sy = { x = bx, y = by }, nil, A.sx or 1.0, A.sy or 1.0
		A.phase, A.t = "turn", 0.0
		return
	end
	if A.phase == "turn" then -- the camera onto the package, with the game's own look controls
		local mx, my = T.coords(me)
		local ok, pitch, _, yaw = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
		if not ok or type(yaw) ~= "number" or type(pitch) ~= "number" or mx == nil then
			A.phase, A.t = "press", 0.0
			return
		end
		local want = math.atan2(-(A.at.x - mx), A.at.y - my)
		local ey = (want - yaw + math.pi) % (2.0 * math.pi) - math.pi
		local ep = -0.55 - pitch
		if (math.abs(ey) < 0.12 and math.abs(ep) < 0.15) or A.t > 4.0 then
			if A.tries % 8 == 0 or A.found ~= nil then
				dbg(string.format("AUTOLOOT SNAP aim%d (camera %.2f off sideways, %.2f up or down)", A.tries, ey, ep))
			end
			A.phase, A.t = "press", 0.0
			return
		end
		if A.last == nil or A.t - A.last.t > 0.35 then -- turning the wrong way? the other way then
			if A.last ~= nil then
				if math.abs(ey) > math.abs(A.last.y) + 0.02 then
					A.sx = -A.sx
				end
				if math.abs(ep) > math.abs(A.last.p) + 0.02 then
					A.sy = -A.sy
				end
			end
			A.last = { t = A.t, y = ey, p = ep }
		end
		pcall(N, "PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->b", 0, 0xA987235F, math.clamp(ey * 1.2, -0.8, 0.8) * A.sx)
		pcall(N, "PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->b", 0, 0xD2047988, math.clamp(ep * 1.2, -0.8, 0.8) * A.sy)
		return
	end
	local c = X.CONTROLS[A.found or A.ctl]
	if A.phase == "press" then
		if A.t > 0.1 and A.t < 0.6 then
			pcall(N, "PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->b", 0, c[1], 1.0)
		end
		local took, past = S.promptsMade > A.booked, X.past > A.past
		if A.t < 3.2 and not took and not past then
			return
		end
		if A.settle == nil then
			A.settle = A.t + 1.2 -- let the grab finish
		end
		if A.t < A.settle then
			return
		end
		A.settle = nil
		A.tries += 1
		local tracked, gone = 0, 0
		for _, sp in S.lootSpots do
			for _, h in sp.props do
				if T.coords(h) ~= nil then
					tracked += 1
				else
					gone += 1
				end
			end
		end
		local b = nil
		for _, o in S.bots do
			if o.isPlayer then
				b = o
			end
		end
		local full = b ~= nil and b.bag >= T.CFG.BAG_MAX * T.CFG.BAGS_PER_PLAYER
		local fills = {}
		for _, f in if b ~= nil then T.Icons.fills(b) else {} do
			table.insert(fills, "$" .. tostring(f))
		end
		dbg(string.format("AUTOLOOT try %d: %s -> %s (package %.1f m off, %.1f m high) | bags %d [%s] | past the limit %d | packages left %d, vanished %d | counter %s, packs in the game's bag %d, taken out %d, second bag on your back %s", A.tries, c[2],
			if past then "TAKEN PAST THE LIMIT" elseif took then "taken" else "nothing", A.dist, A.dz, if b ~= nil then b.bags else -1, table.concat(fills, " "), X.past, tracked, gone, X.bagText, X.count.own, X.count.taken, tostring(X.bags_out(T))))
		dbg(string.format("AUTOLOOT SNAP bag%d", A.tries))
		if (took or past) and A.found == nil then
			A.found = A.ctl
			dbg("AUTOLOOT: the pickup control is " .. c[2])
		end
		A.phase, A.t = "aim", 0.0
		if A.found == nil then
			A.ctl += 1
			if A.ctl > #X.CONTROLS then
				dbg("AUTOLOOT: no control took a package")
				A.phase = "end"
			end
		else
			A.miss = if took or past then 0 else A.miss + 1
			if A.miss >= 2 and not full and A.now ~= nil then
				A.skip = A.skip or {}
				A.skip[A.now] = true
			end
			if A.wasFull then
				A.extra += 1
			end
			A.wasFull = full
			if A.extra >= 3 or (not full and A.miss >= 16) or A.tries > 130 then
				A.phase = "end"
			end
		end
		return
	end
	if A.phase == "end" then
		if A.t < 1.0 then
			return
		end
		X.goods_do("look")
		A.phase, A.t = "count", 0.0
		return
	end
	if A.phase == "count" and A.t <= X.PHOTO.time then
		X.photo_tick(A, T, me)
		return
	end
	if A.phase == "count" then
		dbg(string.format("AUTOLOOT: the mod counted %d package(s) and %d past the limit (%d of them only through the inventory); compare with the goods look above", S.promptsMade, X.past, X.count.fixed))
		T.stop_match(true) -- bag off, goods removed
		A.phase, A.t = "after", 0.0
	end
end

-- The bag photos of the looting test: you stand on the street, seen from the back, the side and a corner.
X.PHOTO = { time = 30.0, tries = { {} } :: { any }, views = { { "back", 0.0 }, { "side", math.pi / 2 }, { "corner", -0.8 }, { "walk", 0.0 }, { "walk", 0.0 }, { "walk", 0.0 } } :: { { any } }, each = 1.2 }
function X.photo_tick(A: any, T: any, me: string)
	local P, N, S = X.PHOTO, T.N, T.S
	local OFF = "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"
	if A.street == nil then
		A.street, A.n, A.next = true, 0, 4.0
		S.guardsDead = true -- the way out is open
		local spot = T.marks.raider[1]
		if spot ~= nil then
			T.set_ped_pos(me, spot.x, spot.y, spot.z)
		end
		P.list = {}
		for i, try in P.tries do
			for v = 1, try.views or #P.views do
				table.insert(P.list, { i, P.views[v] })
			end
		end
		P.time = 4.5 + #P.list * P.each
		return
	end
	if A.t < 3.0 then
		return
	end
	local shot = P.list[A.n + 1]
	if shot == nil then
		return
	end
	local ok, _, _, yaw = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
	if shot[2][1] == "walk" then
		if not A.walks then -- away from the camera, along the street
			A.walks = true
			local _, gx, gy, gz = N(OFF, "h,v3->v3", me, 0.0, 15.0, -1.0)
			N("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", me, gx, gy, gz, 2.0, string.rep("\0", 16), false, 0, -1.0)
		end
	elseif ok and type(yaw) == "number" then
		N("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, (yaw + shot[2][2]) % (2.0 * math.pi))
	end
	if A.t >= A.next then
		A.n += 1
		A.next += P.each
		T.dbg(string.format("AUTOLOOT SNAP %s%d", shot[2][1], A.n))
	end
end

function X.init(T: any)
	X.T = T
	X.prep.init(T)
	local S = T.S
	local CFG = T.CFG
	local marks = T.marks
	local N = T.N
	local ask = T.ask
	local valid = T.valid
	local coords = T.coords
	local dist2d = T.dist2d
	local dbg = T.dbg
	local player_ped = T.player_ped
	local player_vehicle = T.player_vehicle
	local find_object = T.find_object
	local get_vehicle = T.get_vehicle
	local vehicle_failed = T.vehicle_failed
	local in_outline = T.in_outline
	local st_log = T.st_log
	local st_bot_of = T.st_bot_of
	local st_teleport = T.st_teleport
	local set_ped_pos = T.set_ped_pos
	local bot_role = T.bot_role
	local stop_match = T.stop_match
	local WorldNav = T.WorldNav
	local Icons = T.Icons
	-- The road block SUV. Its roof lights never flash in this game version (every mode tried); headlights do.
	X.SUV = { model = Icons.SUV, preset = 0x82D4A58C }
	X.STRIP = T.mm3("prop_am_ld_stinger_01a") or ""

	-- The prep zone: an outline of its own (marked like the building). During the prep guards may
	-- go anywhere in it and raiders are kept out of it; then it is gone and guards are locked in the building.
	function X.in_prep(x: number, y: number, z: number, margin: number?): boolean
		local poly = marks.prepzone
		if S.setupLeft <= 0 or not T.Icons.mark.ready(poly) or not in_outline(x, y, margin, poly) then
			return false
		end
		local low = math.huge
		for _, p in poly do
			low = math.min(low, p.z)
		end
		return z >= low - 5.0 and z <= low + 40.0
	end

	-- ---- Closed floor zones: up to 3 marked outlines, each on ONE floor only (the height you marked it
	-- at). Nobody may go in, on that floor; the floors above and below stay open. ----
	local FLOORS = { "floor1", "floor2", "floor3" }
	local function level(poly: { Spot }): number
		local low = math.huge
		for _, p in poly do
			low = math.min(low, p.z)
		end
		return low
	end

	function X.floor_hit(x: number, y: number, z: number): string?
		for _, role in FLOORS do
			local poly = marks[role]
			if #poly >= 3 then
				local up = z - level(poly)
				if up >= -1.3 and up <= 1.9 and in_outline(x, y, 0.0, poly) then
					return role
				end
			end
		end
		return nil
	end

	-- The nearest spot on this floor outside every closed zone; inside the building when you were in it.
	function X.step_out(x: number, y: number, z: number): (number, number)
		local inB = T.in_building(x, y, z)
		for pass = 1, 2 do
			for ring = 1, 30 do
				for k = 0, 15 do
					local a = k * math.pi / 8
					local ox, oy = x + math.cos(a) * ring, y + math.sin(a) * ring
					if X.floor_hit(ox, oy, z) == nil and (pass == 2 or T.in_building(ox, oy, z) == inB) then
						return ox, oy
					end
				end
			end
		end
		return x, y
	end

	-- ---- The outer lines: corners joined A-B-C-...-A. "policezone": police who are in cannot leave it.
	-- "escape": raiders past it got away once every guard is dead. Not marked: the 1 km ring. ----
	function X.beyond(role: string, x: number, y: number): boolean
		local list = marks[role]
		if Icons.mark.ready(list) then
			return not in_outline(x, y, 0.0, list)
		end
		return dist2d(x, y, T.CFG.MOTEL.x, T.CFG.MOTEL.y) > T.CFG.POLICE_ZONE
	end

	function X.getaway(): string
		return if Icons.mark.ready(marks.escape) then "past the marked escape line" else string.format("%.0f m away", T.CFG.POLICE_ZONE)
	end

	-- Every officer, every tick: remembers where they stood inside, and puts them back there. False: no
	-- marked zone, the main script's ring does it.
	function X.police_back(b: any, h: string, x: number, y: number, z: number, out: boolean): boolean
		if not Icons.mark.ready(marks.policezone) then
			return false
		end
		if not out then
			if b.pzT == nil or S.clock - b.pzT > 0.5 or S.clock < b.pzT then
				b.pzT, b.pzA, b.pzB = S.clock, b.pzB, { x = x, y = y, z = z }
			end
			return true
		end
		if b.isPlayer and not X.prep.outside(nil, true, nil, "radius") then
			return true
		end
		local p = b.pzA or b.pzB
		if p ~= nil then
			set_ped_pos(h, p.x, p.y, p.z)
			pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
			if b.isPlayer then
				pcall(vise.subtitle.show, "Police can't leave the zone", 2500)
			end
		end
		return true
	end

	-- The outer line in force for you, as dots on the map: the police zone for police, the escape line
	-- for raiders once every guard is dead.
	-- Only the dots near you: the game pins every far one to the edge of the radar.
	local ring = { key = "", ids = {} :: { number }, x = 0.0, y = 0.0 }
	function X.outer_role(): string?
		local b = T.me_bot()
		if not S.active or S.state ~= "active" or b == nil or b.dead or b.escaped then
			return nil
		end
		local role = bot_role(b)
		local want = if role == "police" then "policezone" elseif role == "raider" and S.guardsDead then "escape" else nil
		return if want ~= nil and Icons.mark.ready(marks[want]) then want else nil
	end
	function X.outer_map()
		local role = X.outer_role()
		local key = if role ~= nil then role .. S.round else ""
		local px, py = nil :: number?, nil :: number?
		if role ~= nil then
			px, py = coords(player_ped() or "")
		end
		if key == ring.key and (px == nil or py == nil or dist2d(px, py, ring.x, ring.y) < 20.0) then
			return
		end
		for _, id in ring.ids do
			T.remove_blip(id)
		end
		ring.key, ring.ids = key, {}
		if role == nil or px == nil or py == nil then
			return
		end
		ring.x, ring.y = px, py
		for _, e in Icons.mark.edges(marks[role]) do
			local len = dist2d(e.a.x, e.a.y, e.b.x, e.b.y)
			local near = if len > 0 then ((px - e.a.x) * (e.b.x - e.a.x) + (py - e.a.y) * (e.b.y - e.a.y)) / len else 0.0 -- metres along
			for k = math.max(0, math.floor((near - 100.0) / 10.0)), math.floor(math.min(len, near + 100.0) / 10.0) do
				local t = k * 10.0 / len
				local x, y = e.a.x + (e.b.x - e.a.x) * t, e.a.y + (e.b.y - e.a.y) * t
				if #ring.ids < 40 and dist2d(px, py, x, y) < 100.0 then
					local id = T.add_blip_at(x, y, e.a.z, 0x41DD2EAF, 0.35, "line")
					if id ~= nil then
						table.insert(ring.ids, id)
					end
				end
			end
		end
	end

	-- Called for every living player and bot: true when they stood in a closed zone and were moved out.
	function X.floor_gate(b: any, h: string, x: number, y: number, z: number): boolean
		if X.floor_hit(x, y, z) == nil then
			if b.fzT == nil or S.clock - b.fzT > 0.3 or S.clock < b.fzT then
				b.fzT, b.fzA, b.fzB = S.clock, b.fzB, { x = x, y = y, z = z }
			end
			return false
		end
		if b.isPlayer and not X.prep.outside(nil, true, nil, "floor") then
			return true
		end
		local p = b.fzA or b.fzB
		if p ~= nil and dist2d(p.x, p.y, x, y) < 12.0 and math.abs(p.z - z) < 6.0 and X.floor_hit(p.x, p.y, p.z) == nil then
			set_ped_pos(h, p.x, p.y, p.z)
		elseif b.last ~= nil and z > T.bldg_ground_z() + 2.5 and T.in_building(b.last.x, b.last.y, b.last.z) and X.floor_hit(b.last.x, b.last.y, b.last.z) == nil then
			set_ped_pos(h, b.last.x, b.last.y, b.last.z) -- up high: never beside a roof, down into the yard
		else
			local ox, oy = X.step_out(x, y, z)
			set_ped_pos(h, ox, oy, z)
		end
		pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
		if b.isPlayer and S.clock - (X.floorSaid or -10.0) > 4.0 then
			X.floorSaid = S.clock
			pcall(vise.subtitle.show, "Closed area", 2500)
		end
		return true
	end

	function X.floor_counts(): string
		return string.format("flat blocks %d/%d/%d | police zone %d | escape line %d", #marks.floor1, #marks.floor2, #marks.floor3, #marks.policezone, #marks.escape)
	end

	-- The ' key: the pink wall on or off (remembered). Only the picture: the zones themselves stay in force.
	local okw, off = pcall(vise.storage.get, "pink_wall_off")
	X.wallOff = okw and off == true
	function X.wall_toggle()
		X.wallOff = not X.wallOff
		pcall(vise.storage.set, "pink_wall_off", X.wallOff)
		S.roundTag = if X.wallOff then "Pink wall hidden (' shows it again; the zones still work)" else "Pink wall shown"
		pcall(vise.subtitle.show, if X.wallOff then "Pink wall: off" else "Pink wall: on", 1500)
	end

	-- ---- The pink wall: the zone line in force, see-through, like the line of a race ----
	-- Worked out every tick from the camera, drawn on the VISE overlay (so it is drawn over things in
	-- front of it). The screen scale comes from the game's own projection of a point ahead of the camera.
	X.wall = {} :: { { p: { number }, a: number, c: { number }? } } -- corners x1, y1, x2, y2 ... (0..1 of the screen) and strength
	X.wallKind = ""
	X.cam = nil :: { [string]: number }?
	X.WALL_H = 4.0
	local projX, projY = buffer.create(8), buffer.create(8)
	function X.game_project(x: number, y: number, z: number): (number?, number)
		local ok, on = N("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, projX, projY)
		if not ok or on ~= true then
			return nil, 0.0
		end
		return buffer.readf32(projX, 0), buffer.readf32(projY, 0)
	end

	function X.read_cam(): boolean
		X.cam = nil
		local okc, cx, cy, cz = N("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
		local okr, p, _, w = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
		if not okc or not okr or type(cx) ~= "number" or type(p) ~= "number" then
			return false
		end
		local sp, cp, sw, cw = math.sin(p), math.cos(p), math.sin(w), math.cos(w)
		local c = { x = cx, y = cy, z = cz, fx = -sw * cp, fy = cw * cp, fz = sp, rx = cw, ry = sw, ux = sw * sp, uy = -cw * sp, uz = cp, kx = 0.0, ky = 0.0 }
		-- 10 m ahead, 2 m right, 1 m up
		local sx, sy = X.game_project(cx + c.fx * 10 + c.rx * 2 + c.ux, cy + c.fy * 10 + c.ry * 2 + c.uy, cz + c.fz * 10 + c.uz)
		if sx == nil or sx <= 0.5 or sy >= 0.5 then
			return false
		end
		c.kx, c.ky = (sx - 0.5) / 0.2, (0.5 - sy) / 0.1
		X.cam = c
		return true
	end

	-- Right, up and depth of a point as the camera sees it (metres).
	function X.view(x: number, y: number, z: number): (number, number, number)
		local c = X.cam :: { [string]: number }
		local dx, dy, dz = x - c.x, y - c.y, z - c.z
		return dx * c.rx + dy * c.ry, dx * c.ux + dy * c.uy + dz * c.uz, dx * c.fx + dy * c.fy + dz * c.fz
	end

	-- Where the wall's foot goes: the marked height, or the ground below it on a slope (at most 8 m
	-- down). Looked up once per spot, a few per tick; unknown (not loaded) spots are asked again later.
	local feet: { [string]: number } = {}
	local asks = 0
	function X.foot(x: number, y: number, z: number): number
		local key = string.format("%.1f,%.1f,%.1f", x, y, z)
		local f = feet[key]
		if f == nil and asks < 4 then
			asks += 1
			local gz, hit = WorldNav.resolve_ground_z(x, y, z + 1.0, z)
			if hit then
				f = math.clamp(gz - 0.1, z - 8.0, z)
				feet[key] = f
			end
		end
		return f or z
	end

	function X.wall_tick()
		asks = 0
		X.cam = nil
		X.outer_map()
		local ok, err = pcall(X.wall_build) -- a fault in the wall must never stop the whole mode
		if not ok then
			X.wall = {}
			if not X.wallFault then
				X.wallFault = true
				dbg("pink wall: " .. tostring(err))
			end
		end
	end

	function X.wall_build()
		X.wall = {}
		X.wallKind = ""
		local poly: { Spot }? = nil
		local reach = 60.0
		local role = T.role()
		if not S.active then
			if X.OUTLINE[role] then
				poly, X.wallKind = marks[role], "marking"
			end
		elseif S.state == "active" then
			if S.setupLeft > 0 then
				local prep = T.Icons.mark.ready(marks.prepzone)
				poly, X.wallKind = if prep then marks.prepzone else marks.building, if prep then "prepzone" else "building"
			elseif not S.guardsDead then
				poly, X.wallKind = marks.building, "building"
				reach = 14.0 -- during the fight only the part of the line you are close to
			end
		end
		local me = player_ped()
		if me == nil or X.wallOff then
			return
		end
		local px, py, pz = coords(me)
		if px == nil or not X.read_cam() then
			return
		end
		if poly ~= nil and #poly >= 2 then
			local flat = not S.active and marks[role] == poly and string.sub(role, 1, 5) == "floor"
			local far = not S.active and (role == "policezone" or role == "escape")
			X.wall_pieces(poly, reach, px, py, if flat then 0.5 else X.WALL_H, flat, if far then pz else nil, if role == "escape" and far then { 0.25, 1.0, 0.45 } elseif far then { 0.3, 0.55, 1.0 } else nil)
		end
		for _, f in FLOORS do -- flat blocks near your height, from above or below
			local fp = marks[f]
			if #fp >= 3 and (S.active and S.state == "active" or role == f) and math.abs(pz - level(fp)) < 6.0 then
				X.flat_pieces(fp, 25.0, px, py)
				if S.active then
					X.wall_pieces(fp, 25.0, px, py, 0.5, true)
				end
			end
		end
		local outer = X.outer_role()
		if outer ~= nil then
			X.wall_pieces(marks[outer], 80.0, px, py, X.WALL_H, false, pz, if outer == "escape" then { 0.25, 1.0, 0.45 } else { 0.3, 0.55, 1.0 })
		end
	end

	-- Pure checks of the lying surface (no game calls).
	function X.flat_test(): { { any } }
		local function strips(...: number): (number, number)
			local v, l, area = { ... }, {}, 0.0
			for i = 1, #v, 2 do
				table.insert(l, { x = v[i], y = v[i + 1], z = 0.0 })
			end
			local s = X.flat_strips(Icons.mark.edges(l))
			for _, q in s do
				area += (q[2] - q[1]) * (q[4] - q[3])
			end
			return #s, area
		end
		local n1, a1 = strips(0, 0, 10, 0, 10, 10, 0, 10)
		local n2, a2 = strips(0, 0, 12, 0, 12, 12, 8, 12, 8, 4, 4, 4, 4, 12, 0, 12) -- a U
		return {
			{ n1 == 10 and math.abs(a1 - 100) < 0.1, string.format("flat block: a square is covered (%d strips, %.0f m2)", n1, a1) },
			{ n2 == 20 and math.abs(a2 - 112) < 0.1, string.format("flat block: the open middle of a U stays free (%d strips, %.0f m2)", n2, a2) },
		}
	end

	-- One four-cornered piece as the camera sees it, cut off 0.3 m in front of it.
	function X.add_piece(c4: { { number } }, a: number, tint: { number }?)
		local cam = X.cam :: { [string]: number }
		local vs: { { number } } = {}
		for _, q in c4 do
			local vx, vy, vd = X.view(q[1], q[2], q[3])
			table.insert(vs, { vx, vy, vd })
		end
		local out: { number } = {}
		for j = 1, 4 do
			local u, v = vs[j], vs[(j % 4) + 1]
			if u[3] >= 0.3 then
				table.insert(out, 0.5 + u[1] / u[3] * cam.kx)
				table.insert(out, 0.5 - u[2] / u[3] * cam.ky)
			end
			if (u[3] >= 0.3) ~= (v[3] >= 0.3) then
				local t = (0.3 - u[3]) / (v[3] - u[3])
				table.insert(out, 0.5 + (u[1] + (v[1] - u[1]) * t) / 0.3 * cam.kx)
				table.insert(out, 0.5 - (u[2] + (v[2] - u[2]) * t) / 0.3 * cam.ky)
			end
		end
		if #out >= 6 then
			table.insert(X.wall, { p = out, a = math.clamp(a, 0.0, 1.0), c = tint })
		end
	end

	-- The lying surface of a flat block: strips 1 m deep (wider on a big one), cut where the outline runs.
	function X.flat_pieces(poly: { Spot }, reach: number, px: number, py: number)
		local sides, z0 = Icons.mark.edges(poly), level(poly) - 0.95
		for _, s in X.flat_strips(sides) do
			local d = dist2d(px, py, math.clamp(px, s[1], s[2]), (s[3] + s[4]) / 2)
			if d < reach and #X.wall < 160 then
				X.add_piece({ { s[1], s[3], z0 }, { s[2], s[3], z0 }, { s[2], s[4], z0 }, { s[1], s[4], z0 } }, (reach - d) / (reach * 0.4))
			end
		end
	end
	function X.flat_strips(sides: { any }): { { number } } -- { x from, x to, y from, y to }
		local lo: number, hi: number = math.huge, -math.huge
		for _, e in sides do
			lo, hi = math.min(lo, e.a.y, e.b.y), math.max(hi, e.a.y, e.b.y)
		end
		local out: { { number } } = {}
		local base: number, span: number = lo :: any, (hi :: any) - (lo :: any)
		if span <= 0 then
			return out
		end
		local rows = math.clamp(math.ceil(span), 1, 50)
		local deep = span / rows
		for k = 0, rows - 1 do
			local y, xs = base + (k + 0.5) * deep, {} :: { number }
			for _, e in sides do
				local a, b = e.a, e.b
				if (a.y <= y) ~= (b.y <= y) then
					table.insert(xs, a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y))
				end
			end
			table.sort(xs)
			for i = 1, #xs - 1, 2 do
				table.insert(out, { xs[i], xs[i + 1], base + k * deep, base + (k + 1) * deep })
			end
		end
		return out
	end

	-- flat: stands on the marked height (a floor inside a building), not on the ground below it.
	-- own: your height, for lines so long that the marked corners say nothing about the ground here.
	function X.wall_pieces(poly: { Spot }, reach: number, px: number, py: number, tall: number, flat: boolean, own: number?, tint: { number }?)
		for _, e in T.Icons.mark.edges(poly) do
			if e.kind == "gap" or (S.active and e.kind == "solo") then
				continue -- only what you marked; a line that blocks nobody is shown while marking only
			end
			local a, b = e.a, e.b
			local len = dist2d(a.x, a.y, b.x, b.y)
			if len < 0.3 then
				continue
			end
			local parts = math.max(1, math.ceil(len / 3.0))
			-- only the stretch within reach of you: a line may be kilometres long
			local near = ((px - a.x) * (b.x - a.x) + (py - a.y) * (b.y - a.y)) / (len * len)
			for k = math.max(0, math.floor((near - reach / len) * parts)), math.min(parts - 1, math.ceil((near + reach / len) * parts)) do
				local t0, t1 = k / parts, (k + 1) / parts
				local x0, y0, z0 = a.x + (b.x - a.x) * t0, a.y + (b.y - a.y) * t0, a.z + (b.z - a.z) * t0 - 1.1
				local x1, y1, z1 = a.x + (b.x - a.x) * t1, a.y + (b.y - a.y) * t1, a.z + (b.z - a.z) * t1 - 1.1
				if own ~= nil then
					z0, z1 = own - 1.1, own - 1.1
				end
				local d = dist2d(px, py, (x0 + x1) / 2, (y0 + y1) / 2)
				if d < reach and #X.wall < 160 then
					-- the piece's 4 corners
					local c4 = { { x0, y0, if flat then z0 else X.foot(x0, y0, z0) }, { x1, y1, if flat then z1 else X.foot(x1, y1, z1) }, { x1, y1, z1 + tall }, { x0, y0, z0 + tall } }
					X.add_piece(c4, (reach - d) / (reach * 0.4), tint)
				end
			end
		end
	end

	-- Fills each piece with upright strips (the overlay only has straight boxes), brighter at the foot.
	function X.wall_draw()
		X.down.draw()
		X.prep.draw()
		if #X.wall == 0 then
			return
		end
		local w: number, h: number = vise.ui.viewport_size()
		if w <= 0 or h <= 0 then
			return
		end
		local STEP: number = 4
		for _, q in X.wall do
			local p: { number } = q.p
			local n = #p // 2
			local c: { number } = q.c or { 1.0, 0.25, 0.7 }
			local lo: number, hi: number = math.huge, -math.huge
			for i = 1, n do
				lo, hi = math.min(lo, p[i * 2 - 1] * w), math.max(hi, p[i * 2 - 1] * w)
			end
			local first: number = math.max(0, math.ceil(lo / STEP - 0.5))
			local last: number = math.min(math.floor(w / STEP), math.floor((hi :: any) / STEP - 0.5))
			for s = first, last do
				local x = (s + 0.5) * STEP
				local top, foot = math.huge, -math.huge
				for i = 1, n do
					local j = (i % n) + 1
					local ax, ay, bx, by = p[i * 2 - 1] * w, p[i * 2] * h, p[j * 2 - 1] * w, p[j * 2] * h
					if (ax <= x) ~= (bx <= x) then
						local y = ay + (by - ay) * (x - ax) / (bx - ax)
						top, foot = math.min(top, y), math.max(foot, y)
					end
				end
				top, foot = math.max(top, 0), math.min(foot, h)
				if foot - top >= 1 then
					if not vise.ui.draw_rect_gradient(s * STEP, top, STEP, foot - top, c[1], c[2], c[3], 0.10 * q.a, c[1], c[2], c[3], 0.42 * q.a, 1) then
						vise.ui.draw_rect(s * STEP, top, STEP, foot - top, c[1], c[2], c[3], 0.25 * q.a)
					end
				end
			end
		end
	end

	-- size: a line dot stays small (4.5); a bigger one also gets a white rim.
	function X.bake(letter: string, r: number, g: number, b: number, size: number?): string
		local W = 32
		local buf = buffer.create(W * W * 4)
		local glyph = Icons.FONT[letter]
		local dot = letter == "." -- a line dot: a small disc (the blip scale does not shrink icons)
		for y = 0, W - 1 do
			for x = 0, W - 1 do
				local dx, dy = x - 15.5, y - 15.5
				local d2 = dx * dx + dy * dy
				if dot then
					local rad = size or 4.5
					if d2 <= rad * rad then
						local o = (y * W + x) * 4
						local rim = size ~= nil and d2 > (rad - 1.8) * (rad - 1.8)
						buffer.writeu8(buf, o, if rim then 255 else r)
						buffer.writeu8(buf, o + 1, if rim then 255 else g)
						buffer.writeu8(buf, o + 2, if rim then 255 else b)
						buffer.writeu8(buf, o + 3, 255)
					end
				elseif d2 <= 240.25 then -- 15.5^2
					local o = (y * W + x) * 4
					local cr, cg, cb = r, g, b
					if d2 > 182.25 then -- 13.5^2: white rim
						cr, cg, cb = 255, 255, 255
					end
					local gx, gy = (x - 9) // 3, (y - 6) // 3
					if x >= 9 and y >= 6 and gx < 5 and gy < 7 and string.sub(glyph[gy + 1], gx + 1, gx + 1) == "1" then
						cr, cg, cb = 255, 255, 255
					end
					buffer.writeu8(buf, o, cr)
					buffer.writeu8(buf, o + 1, cg)
					buffer.writeu8(buf, o + 2, cb)
					buffer.writeu8(buf, o + 3, 255)
				end
			end
		end
		return buffer.tostring(buf)
	end

	-- A disc with a dark down arrow, drawn like the one the game puts on its own markers.
	function X.arrow_disc(r: number, g: number, b: number): string
		local buf = buffer.create(32 * 32 * 4)
		for y = 0, 31 do
			for x = 0, 31 do
				local side = math.abs(x - 15.5)
				if math.sqrt(side * side + (y - 15.5) * (y - 15.5)) < 15 then
					local o = (y * 32 + x) * 4
					local line = side < 8.5 and math.abs(y - (20 - side * 0.9)) < 2.6
					buffer.writeu8(buf, o, if line then 0 else r)
					buffer.writeu8(buf, o + 1, if line then 0 else g)
					buffer.writeu8(buf, o + 2, if line then 0 else b)
					buffer.writeu8(buf, o + 3, 255)
				end
			end
		end
		return buffer.tostring(buf)
	end

	-- Testing only: you also see every enemy through walls (guards and raiders red, police blue).
	-- Set to false for a real match: then only your team is marked, and police are dots on the map.
	X.TEST_VIEW = true
	X.OVERHEAD = { mate = true, down = true, foe = true, cop = true } :: { [string]: boolean } -- markers over a head

	function X.icons_tick() -- bakes the next missing icon (one per tick)
		if not Icons.tried.police then
			-- The game's own round map dot (BLIP_STYLE_OBJECTIVE_CHASE: map and compass only), in police blue.
			-- Its BLIP_STYLE_COP can be made and moved, but is never drawn for us.
			Icons.tried.police = true
			local okp, st, err = pcall(Icons.ui.map.style, "thraxa_style_police", { parent = 0x5E48AAF2, sprite_color = 0x2D7BFF, frame_color = 0x2D7BFF })
			if okp and st ~= nil then
				Icons.style.police = st
			else
				dbg(string.format("map icon police: style refused (%s)", tostring(err or st)))
			end
			return
		end
		for kind, def in Icons.KINDS do
			if not Icons.tried[kind] then
				Icons.tried[kind] = true
				local pic: any = { rgba = if X.OVERHEAD[kind] then X.arrow_disc(255, 255, 255) else X.bake(def[1], def[2], def[3], def[4], def[5]), width = 32, height = 32 }
				local look: any = {}
				if kind == "loot" then -- shows in the world and through walls, with its own picture
					pic.shape, pic.fit = "circle", "cover"
					look.parent, look.frame_color, look.sprite_color = 0x3EE98B8E, def[2] * 65536 + def[3] * 256 + def[4], 0xFFFFFF -- BLIP_STYLE_LOOT_OBJECTIVE
				end
				if X.OVERHEAD[kind] then -- the game's own marker that also shows in the world, in the team's colour with a down arrow
					pic.shape, pic.fit, pic.ground = "circle", "cover", 0xFFFFFF
					look.parent, look.frame_color = 0x3EE98B8E, def[2] * 65536 + def[3] * 256 + def[4] -- BLIP_STYLE_LOOT_OBJECTIVE
					look.sprite_color = look.frame_color -- a white picture, coloured by the game: its own up/down arrow for other floors is green too
				end
				if def[5] ~= nil then -- a dot: a round icon in one colour, without the game's teal frame
					pic.shape, pic.fit, pic.ground, pic.rim, pic.rim_color = "circle", "cover", def[2] * 65536 + def[3] * 256 + def[4], 3, 0xFFFFFF
					look.frame_color = pic.ground
				end
				local okb, sp, err = pcall(Icons.ui.map.sprite, "thraxa_icon_" .. kind, pic)
				if okb and sp ~= nil then
					look.sprite = sp
					local oks, st, err2 = pcall(Icons.ui.map.style, "thraxa_style_" .. kind, look)
					if oks and st ~= nil then
						Icons.style[kind] = st
					else
						dbg(string.format("map icon %s: style refused (%s)", kind, tostring(err2 or st)))
					end
				else
					dbg(string.format("map icon %s: sprite refused (%s)", kind, tostring(err or sp)))
				end
				return
			end
		end
	end

	-- Who sees whom on the map: your own team always, and guards and raiders also see the police.
	-- Guards and raiders never see each other, and the police see neither.
	function X.on_map(viewer: string, role: string): boolean
		return viewer == role or role == "police"
	end

	-- The role of the player this round (the map and the head arrows are theirs).
	function X.my_role(): string
		for _, b in S.bots do
			if b.isPlayer then
				return bot_role(b)
			end
		end
		return ""
	end

	X.tt = {} :: { [string]: any } -- the self-tests' own notes
	-- ---- Markers that follow someone: one per bot or car, made once and then moved ----
	-- The game draws them. Your team's is also in the world, over the head and through walls.
	X.HEAD = 1.15 -- how far over the middle of the body it sits
	X.markers = {} :: { [string]: { id: number, kind: string, seen: boolean } }
	X.made = 0 -- markers made so far (self-test: must not grow while nobody spawns)

	function X.marks_begin()
		for _, m in X.markers do
			m.seen = false
		end
	end

	function X.mark(h: string, x: number, y: number, z: number, kind: string, scale: number?): number?
		local m = X.markers[h]
		if m ~= nil and m.kind == kind then
			local ok, there = N("MAP::SET_BLIP_COORDS", "i32,v3->b", m.id, x, y, z)
			if ok and there == true then
				m.seen = true
				return m.id
			end
		end
		if m ~= nil then
			T.remove_blip(m.id)
			X.markers[h] = nil
		end
		if Icons.style[kind] == nil then
			return nil -- the icon is not ready yet: next time
		end
		local id = T.add_blip_at(x, y, z, 0x41DD2EAF, scale, kind)
		if id ~= nil then
			X.made += 1
			X.markers[h] = { id = id, kind = kind, seen = true }
		end
		return id
	end

	function X.marks_end()
		for h, m in X.markers do
			if not m.seen then
				T.remove_blip(m.id)
				X.markers[h] = nil
			end
		end
	end

	function X.heads_tick() -- every frame, so the marker stays on a running teammate
		if X.tt.dots ~= nil and S.clock > X.tt.dotsEnd then
			for _, id in X.tt.dots do
				T.remove_blip(id)
			end
			X.tt.dots = nil
		end
		for h, m in X.markers do
			if X.OVERHEAD[m.kind] and valid(h) then
				local x, y, z = coords(h)
				if x ~= nil then
					N("MAP::SET_BLIP_COORDS", "i32,v3->b", m.id, x, y, z + X.HEAD)
				end
			end
		end
	end

	-- ---- Doors: the game itself keeps some doors of the building locked, barred or jammed (no key, and a
	-- sticky bomb does not hold on them). In a match they are opened up, afterwards the game has them back.
	-- By their fixed numbers only: OBJECT::_GET_DOOR_FROM_ENTITY adds whatever you ask about to the game's
	-- short door list, and once that is full the next call crashes the game. Never call it here. ----
	local DOOR_SHUT = 0x200401 -- locked (bit 0), barred (bit 10), jammed (bit 21)
	X.DOORS = {
		{ d = "0xC6893B602C25F7B5", x = -6838.8, y = 4000.7, z = 11.6 }, -- vise-validate: model-hash door (the gate under the stairs)
		{ d = "0x3EDE5E008EDE8A38", x = -6844.5, y = 3991.1, z = 7.1 }, -- vise-validate: model-hash door
		{ d = "0xA76801E7FA8A1923", x = -6839.6, y = 3992.3, z = 7.1 }, -- vise-validate: model-hash door
		{ d = "0x9E81EBF8275F30B8", x = -6838.8, y = 3993.4, z = 7.1 }, -- vise-validate: model-hash door
		{ d = "0x925B7716564720E0", x = -6861.3, y = 3975.6, z = 16.1 }, -- vise-validate: model-hash door (barred)
		{ d = "0xAC7691EA189221AC", x = -6870.8, y = 3966.2, z = 7.1 }, -- vise-validate: model-hash door (jammed)
		{ d = "0xA600296604AA5ADE", x = -6856.1, y = 3970.8, z = 7.1 }, -- vise-validate: model-hash door (jammed)
	}
	X.doors = { last = 0.0, open = {} :: { [string]: boolean } }

	function X.door_shut(d: string): boolean -- false too for a door the game has not loaded
		return ask("OBJECT::_IS_LOCKED_DOOR", "u64->b", d) == true or ask("OBJECT::_IS_BARRED_DOOR", "u64->b", d) == true or ask("OBJECT::_IS_STUCK_DOOR", "u64->b", d) == true
	end

	function X.doors_tick()
		if not S.active or S.state ~= "active" or S.clock - X.doors.last < 1.0 then
			return
		end
		X.doors.last = S.clock
		for _, q in X.DOORS do
			if X.door_shut(q.d) and T.in_building(q.x, q.y, q.z, 5.0) then
				-- door, by a script, which bits, their new values, bits to leave alone
				N("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", q.d, true, DOOR_SHUT, 0, 0)
				if not X.doors.open[q.d] then
					X.doors.open[q.d] = true
					dbg(string.format("door %s at %.1f,%.1f,%.1f opened up (still shut: %s)", q.d, q.x, q.y, q.z, tostring(X.door_shut(q.d))))
				end
			end
		end
	end

	function X.doors_restore()
		for d in X.doors.open do
			N("OBJECT::_CLEAR_DOOR_FLAGS_REQUEST", "u64,b->", d, true)
			X.doors.open[d] = nil
		end
	end

	-- Self-test: the locked gate under the stairs. You walk through it; afterwards it locks again. True when finished.
	function X.door_check(st: any): boolean
		local tt = X.tt
		local gx, gy, gz = -6838.8, 3999.75, 12.65
		if tt.doorStep == nil then
			if not T.in_building(gx, gy, gz, 5.0) then
				st_log(nil, "doors: the gate of the test is not in your building")
				return true
			end
			X.doors_restore()
			tt.doorStep, st.t = 1, 0.0
			st_teleport(gx, gy, gz)
		elseif tt.doorStep == 1 and st.t > 3.0 then
			local n = 0
			for d in X.doors.open do
				n += 1
			end
			for _, q in X.DOORS do -- every one on the list, not only those opened up
				st_log(not X.door_shut(q.d), string.format("doors: %s is open for you (opened up: %s, in the building: %s)", q.d, tostring(X.doors.open[q.d] == true), tostring(T.in_building(q.x, q.y, q.z, 5.0))))
			end
			tt.door = X.DOORS[1].d
			st_log(X.doors.open[tt.door] == true, string.format("doors: %d shut door(s) opened up, the gate too", n))
			if not X.doors.open[tt.door] then
				tt.doorStep = nil
				return true
			end
			tt.doorStep, tt.doorMoved, st.t = 2, false, 0.0
			N("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", player_ped(), gx + 1.9, gy + 2.6, gz - 1.0, 1.0, string.rep("\0", 16), false, 0, -1.0)
		elseif tt.doorStep == 2 then
			local ok, shut = N("OBJECT::IS_DOOR_CLOSED", "u64->b", tt.door)
			if ok and shut == false then
				tt.doorMoved = true
			end
			if st.t > 8.0 or (tt.doorMoved and st.t > 3.0) then
				local x, y = coords(player_ped() or "")
				st_log(tt.doorMoved, string.format("doors: the gate swung open when you walked into it (%.1f m from where you stood)", if x ~= nil then dist2d(x, y, gx, gy) else -1))
				dbg("SELFTEST SNAP door")
				tt.doorStep, st.t = 3, 0.0
			end
		elseif tt.doorStep == 3 and st.t > 1.5 then
			X.doors_restore()
			st_log(X.door_shut(tt.door), "doors: locked again once it is given back to the game")
			N("TASK::CLEAR_PED_TASKS", "h,b,b->", player_ped(), true, false)
			tt.doorStep = nil
			return true
		end
		return false
	end

	-- Self-test: a teammate 4 m ahead of you, where the camera looks (for the arrow check and its photo).
	function X.sight_setup()
		local x, y, z = coords(player_ped())
		local ok, _, _, yaw = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
		local mate = st_bot_of(X.my_role())
		X.tt.dots, X.tt.dotsEnd = {}, S.clock + 8.0
		for k = 1, 2 do -- two police dots beside you for the photo
			local id = if x ~= nil then T.add_blip_at(x + 14.0 * (k * 2 - 3), y + 14.0, z, 0x333FC632, 0.6, "police") else nil
			if id ~= nil then
				table.insert(X.tt.dots, id)
			end
		end
		if x ~= nil and ok and mate ~= nil and mate.handle ~= nil then
			set_ped_pos(mate.handle, x - math.sin(yaw) * 4.0 + math.cos(yaw) * 1.5, y + math.cos(yaw) * 4.0 + math.sin(yaw) * 1.5, z)
		end
	end

	-- Self-test: who is on the map and who has an arrow. late: the police are on the scene.
	function X.sight_check(late: boolean)
		local rule = X.on_map("raider", "police") and X.on_map("guard", "police") and not X.on_map("raider", "guard") and not X.on_map("guard", "raider")
			and not X.on_map("police", "raider") and not X.on_map("police", "guard")
		local mine = X.my_role()
		local seen: { [string]: number }, live: { [string]: number } = { guard = 0, raider = 0, police = 0 }, { guard = 0, raider = 0, police = 0 }
		for _, b in S.bots do
			if not b.isPlayer and not b.dead and not b.escaped and b.handle ~= nil and valid(b.handle) then
				local r = bot_role(b)
				live[r] += 1
				seen[r] += if b.blip ~= nil then 1 else 0
			end
		end
		local enemy = if mine == "raider" then "guard" else "raider"
		local want = if X.TEST_VIEW then live[enemy] else 0
		st_log(rule and live[enemy] > 0 and seen[enemy] == want, string.format("map: you (%s) see %d of %d %ss (want %d, test view %s)", mine, seen[enemy], live[enemy], enemy, want, tostring(X.TEST_VIEW)))
		if late then
			st_log(live.police == 0 or seen.police > 0, string.format("map: %d of %d officers have a blue dot (see the photo \"police\")", seen.police, live.police))
			return
		end
		st_log(Icons.style.mate ~= nil, "map: the team marker is ready")
		st_log(live[mine] > 0 and seen[mine] == live[mine], string.format("map: %d of %d teammates shown", seen[mine], live[mine]))
		-- each marker against the head it belongs to, and: are they moved, not made again?
		local n: number, worst: number = 0, 0.0
		X.heads_tick()
		for h, m in X.markers do
			if m.kind == "mate" and valid(h) then
				local x, y, z = coords(h)
				local ok, bx, by, bz = N("MAP::GET_BLIP_COORDS", "i32->v3", m.id)
				if x ~= nil and ok and type(bx) == "number" then
					n += 1
					worst = math.max(worst, dist2d(x, y, bx, by) + math.abs(bz - z - X.HEAD))
				end
			end
		end
		st_log(if n == 0 then nil else worst < 0.3, string.format("team markers: %d checked, at most %.2f m off the head", n, worst))
		X.tt.made0, X.tt.madeAt, X.tt.madeN = X.made, S.clock, live[mine]
	end

	-- Self-test: officers walk into the locked building and are not put out of it. True when finished.
	function X.police_in_check(st: any): boolean
		local first, went = nil, 0
		for _, b in S.bots do
			if bot_role(b) == "police" then
				went += if b.wentIn then 1 else 0
				if first == nil and not b.dead and b.handle ~= nil and valid(b.handle) then
					first = b
				end
			end
		end
		if st.step == 76 then
			if st.t - (X.tt.polT or -9.0) >= 5.0 or st.t < (X.tt.polT or 0.0) then
				X.tt.polT = st.t
				for _, b in S.bots do
					local h = b.handle
					if bot_role(b) == "police" and not b.dead and h ~= nil and valid(h) then
						local x, y, z = coords(h)
						local cx, cy = T.raid_target()
						local tx, ty = coords(b.target or "")
						if x ~= nil then
							dbg(string.format("police officer %d: at %.0f,%.0f,%.1f, out %s, in outline %s, %.0f m to go, target %s, sees %s, in car %s", b.idx, x, y, z, tostring(b.entered), tostring(in_outline(x, y)),
								dist2d(x, y, cx, cy), if tx ~= nil then string.format("%.0f m", dist2d(x, y, tx, ty)) else "none",
								tostring(b.target ~= nil and ask("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,i32->b", h, b.target, 17)), tostring(ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", h, false))))
						end
					end
				end
			end
			if went == 0 and first ~= nil and st.t < 75.0 and S.state == "active" then
				return false
			end
			st_log(if went == 0 and first == nil then nil else went > 0, string.format("police: %d officers went into the building on their own (%.0f s)", went, st.t))
			X.sight_check(true)
			dbg("SELFTEST SNAP police")
			if first == nil then
				return true
			end
			local sx, sy, sz = 0.0, 0.0, 0.0
			for _, b in S.bots do
				if bot_role(b) == "guard" then
					sx, sy, sz = b.spawn.x, b.spawn.y, b.spawn.z
					break
				end
			end
			st.bot = first.handle
			X.tt.inAt = { x = sx, y = sy }
			set_ped_pos(first.handle, sx, sy, sz)
			st.step, st.t = 77, 0.0
			return false
		end
		if st.t < 2.0 then
			return false
		end
		local x, y = coords(st.bot or "")
		local at = X.tt.inAt
		if X.tt.doorStep == nil then
			st_log(if x == nil then nil else dist2d(x, y, at.x, at.y) < 15.0 and in_outline(x, y), string.format("police: an officer in the building stays in it (guards dead: %s, %.1f m from where they stood)", tostring(S.guardsDead), if x ~= nil then dist2d(x, y, at.x, at.y) else -1))
			if X.tt.made0 ~= nil then
				st_log(X.made - X.tt.made0 < 40, string.format("markers: %d made in the last %.0f s (they are moved, not made again)", X.made - X.tt.made0, S.clock - X.tt.madeAt))
			end
		end
		if not X.door_check(st) then
			return false
		end
		st.bot = nil
		return true
	end

	-- Road blocks (two police SUVs nose to nose across the road) and spike traps (a strip across the road
	-- and a police car beside it), one per mark, there from the start of the round. A mark's heading is
	-- the way you faced: along the road.
	X.stripSize = nil :: { len: number, turn: number }?
	function X.block_car(key: string, x: number, y: number, z: number, hd: number, kind: { model: string, preset: number }): boolean
		if X.block.done[key] then
			local v = X.block.cars[key]
			if v ~= nil and valid(v) and not Icons.carNear[v] then
				local me = player_ped()
				local px, py = coords(me)
				if px ~= nil and dist2d(px, py, x, y) < 80.0 then
					Icons.carNear[v] = true
					Icons.on_wheels(v, x, y, z, hd) -- the ground is loaded now: down onto it
					X.block.lockAt[key] = S.clock + 2.0
				end
			elseif v ~= nil and valid(v) and X.block.lockAt[key] ~= nil then
				-- Stands on its wheels: held there, or passing traffic shoves it out of line. Yours if you get in.
				if player_vehicle() == v then
					X.block.lockAt[key] = nil
					pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, false)
				elseif S.clock >= X.block.lockAt[key] and not X.block.locked[key] then
					local up = Icons.height(v)
					local vx, vy = coords(v)
					if up ~= nil and up < 1.0 and vx ~= nil and dist2d(vx, vy, x, y) > 0.4 then
						Icons.on_wheels(v, x, y, z, hd) -- traffic shoved it: back on its spot, held a moment later
						X.block.lockAt[key] = S.clock + 0.4
					elseif up ~= nil and up < 1.0 then
						X.block.locked[key] = true
						pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", v, hd % (2.0 * math.pi))
						pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, true)
						pcall(N, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", v, true, true, false) -- headlights on
						Icons.siren(v) -- again: the light bar of a car just given its police version can stay dark
						dbg(string.format("%s: on the ground (%.2f m), held in place", key, up))
					else -- still in the air, or the ground there is not loaded yet: down again
						X.block.lockAt[key] = S.clock + 1.5
						if up ~= nil then
							Icons.on_wheels(v, x, y, z, hd)
						end
					end
				end
			end
			return true
		end
		local v = get_vehicle(key, kind.model, x, y, z, math.deg(hd))
		if v ~= nil then
			pcall(N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", v, kind.preset)
			Icons.on_wheels(v, x, y, z, hd)
			pcall(N, "VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", v, true) -- lights, no noise
			Icons.siren(v)
			Icons.carNear[v] = nil
			X.block.cars[key] = v
			X.block.done[key] = true
			dbg(string.format("%s: police car at %.0f,%.0f,%.0f", key, x, y, z))
		elseif vehicle_failed(key) then
			X.block.done[key] = true
		end
		return X.block.done[key] == true
	end

	function X.strip_tick(i: number, p: Spot)
		local st = X.block.strips[i]
		if st == nil then
			st = { step = 0, t = 0.0, hit = {}, hs = {}, lost = 0 }
			X.block.strips[i] = st
		end
		local hd = p.h or 0.0
		local me = player_ped()
		local px, py = coords(me)
		local size = X.stripSize
		if size == nil or px == nil then
			return
		end
		local ex, ey = math.cos(hd), math.sin(hd) -- across the road
		-- The strips themselves, one after another, once you are within 70 m (the game keeps no objects far away).
		local k = #st.hs + st.lost + 1
		if k <= X.PIECES and dist2d(px, py, p.x, p.y) < 70.0 then
			local off = (k - (X.PIECES + 1) / 2) * size.len
			local ox, oy = p.x + ex * off, p.y + ey * off
			if st.step == 0 then
				local ok, res = N("VISE::_CREATE_OBJECT", "u64,v3,b->i32", X.STRIP, ox, oy, p.z - 0.9, false)
				st.step, st.t = 1, S.clock
				if not ok or res ~= 1 then
					st.step, st.lost = 0, st.lost + 1
					dbg("spike strip: create failed " .. tostring(res))
				end
			elseif S.clock - st.t > 0.3 then
				local taken: { [string]: boolean } = {}
				for _, o in st.hs do
					taken[o] = true
				end
				local h = find_object(ox, oy, p.z - 0.9, 2.5, taken, X.STRIP)
				if h ~= nil then
					table.insert(st.hs, h)
					st.step = 0
					local gz, hit = WorldNav.resolve_ground_z(ox, oy, p.z, p.z)
					pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
					pcall(N, "ENTITY::_PREVENT_ENTITY_INTERACTION", "h,b->", h, true)
					pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", h, (hd + size.turn) % (2.0 * math.pi))
					pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, ox, oy, (if hit then gz else p.z - 1.0) + 0.03, false, false, false, 0.0)
					pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
					dbg(string.format("spike strip %d, piece %d at %.0f,%.0f,%.0f", i, k, ox, oy, p.z))
				elseif S.clock - st.t > 6.0 then
					st.step, st.lost = 0, st.lost + 1
					dbg("spike strip made but not found")
				end
			end
		end
		-- Tyres: your car and the raiders' vans, whichever rolls over the strip (police cars know where it is).
		local rx, ry = ex * size.len * X.PIECES / 2, ey * size.len * X.PIECES / 2
		local cars = table.clone(S.raiderCars)
		local mine = player_vehicle()
		if mine ~= nil and not table.find(cars, mine) then
			table.insert(cars, mine)
		end
		for _, v in cars do
			local x, y, z = coords(v)
			if x ~= nil and not st.hit[v] and math.abs(z - p.z) < 3.0 and T.seg_dist(x, y, p.x - rx, p.y - ry, p.x + rx, p.y + ry) < 2.0 then
				st.hit[v] = true
				pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", v, false)
				for _, wheel in { 0, 1, 4, 5 } do
					pcall(N, "VEHICLE::SET_VEHICLE_TYRE_BURST", "h,i32,b,f32->", v, wheel, true, 1000.0)
				end
				dbg(string.format("spike strip %d: tyres burst", i))
			end
		end
	end

	function X.blocks_tick()
		if not Icons.set.police() then -- guards against raiders only: no police cars on the roads either
			return
		end
		for i, p in Icons.spawns.list("roadblock") do
			local hd = p.h or 0.0
			local rx, ry = math.cos(hd), math.sin(hd) -- across the road
			if i > CFG.ROADBLOCKS or not X.block_car("roadblock" .. i .. "a", p.x - rx * 3.1, p.y - ry * 3.1, p.z - 1.0, hd - math.pi / 2, X.SUV)
				or not X.block_car("roadblock" .. i .. "b", p.x + rx * 3.1, p.y + ry * 3.1, p.z - 1.0, hd + math.pi / 2, X.SUV) then
				break
			end
		end
		local spikes = Icons.spawns.list("spikes")
		if #spikes == 0 or X.STRIP == "" then
			return
		end
		if X.stripSize == nil then -- which way the prop is long, and how long
			pcall(N, "STREAMING::REQUEST_MODEL", "u64->", X.STRIP)
			if not ask("STREAMING::HAS_MODEL_LOADED", "u64->b", X.STRIP) then
				return
			end
			local lo, hi = buffer.create(32), buffer.create(32)
			local len, turn = 4.0, 0.0
			if N("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", X.STRIP, lo, hi) then
				local lx, ly = buffer.readf32(hi, 0) - buffer.readf32(lo, 0), buffer.readf32(hi, 4) - buffer.readf32(lo, 4)
				if math.max(lx, ly) > 0.5 and math.max(lx, ly) < 20.0 then
					len, turn = math.max(lx, ly), if ly > lx then math.pi / 2 else 0.0
				end
				dbg(string.format("spike strip model: %.2f x %.2f m", lx, ly))
			end
			X.stripSize = { len = len, turn = turn }
		end
		local size = X.stripSize :: { len: number, turn: number }
		for i, p in spikes do
			if i > CFG.SPIKE_TRAPS then
				break
			end
			X.strip_tick(i, p)
			local hd = p.h or 0.0
			local side = size.len * X.PIECES / 2 + 1.5
			if not X.block_car("spikes" .. i, p.x + math.cos(hd) * side, p.y + math.sin(hd) * side, p.z - 1.0, hd, Icons.POLICE[1]) then
				break
			end
		end
	end

	-- What to do for each kind of mark (shown when 0 switches to it).
	X.MARK_HELP = {
		building = "Marking the building: two points = one line, the next line can start anywhere. Hold {shot} and shoot, aim + {save}, or a map waypoint. {undo} takes back the last point",
		prepzone = "Marking the PREP ZONE (where guards may go during the prep): lines of two points, as for the building (aim + {save}, hold {shot} and shoot, or a map waypoint)",
		floor1 = "Marking FLAT BLOCK 1 (roof, floor or ground): stand on it and mark its corners in order (aim + {save}, or hold {shot} and shoot). Nobody may be on it; above and below stay open",
		floor2 = "Marking FLAT BLOCK 2 (roof, floor or ground): stand on it and mark its corners in order (aim + {save}, or hold {shot} and shoot)",
		floor3 = "Marking FLAT BLOCK 3 (roof, floor or ground): stand on it and mark its corners in order (aim + {save}, or hold {shot} and shoot)",
		policezone = "Marking the POLICE ZONE: corners joined A-B-C and back to A, easiest with map waypoints. Police who are in cannot leave it",
		escape = "Marking the ESCAPE LINE: corners joined A-B-C and back to A, easiest with map waypoints. Raiders who get past it with all guards dead got away",
	} :: { [string]: string }

	-- The "cars" test: photos of police cars to choose from, one after another on the road (no match).
	X.CANDIDATES = {
		{ "buffalo6_a", "0x006FB8715D528CAE", 0x845C4327 }, -- vise-validate: model-hash buffalo6
		{ "buffalo6_c", "0x006FB8715D528CAE", 0x6FCFC207 }, -- vise-validate: model-hash buffalo6
		{ "landstalker2", "0x0969E976D376E60B", 0x82D4A58C }, -- vise-validate: model-hash landstalker2
	} :: { { any } }
	-- The game does not delete these: ours go to the pool, others are frozen and hidden far below the road.
	function X.put_away(v: string)
		if T.return_vehicle(v) then
			return
		end
		local x, y, z = coords(v)
		pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", v, true, true)
		pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", v, x or 0.0, y or 0.0, (z or 0.0) - 60.0, false, false, false, 0.0)
		pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, true)
		pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", v, false)
	end

	function X.cars_test(st: any)
		local i = st.step - 119
		local c = X.CANDIDATES[i]
		local me = player_ped()
		local _, _, _, yaw = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
		local fx, fy = -math.sin(yaw), math.cos(yaw)
		local px, py, pz = -6560.0, 3947.0, 11.0
		if c == nil then
			st.step, st.t = 9, 0.0
			return
		end
		if st.takes == 0 then
			st.takes = 1
			st_teleport(px - fx * 7.0, py - fy * 7.0, pz + 0.5)
			st.fc0 = 0
		elseif st.t < (if i == 1 then 4.0 else 0.5) or me == nil then
			return
		elseif i == 1 and st.fc0 < 18 then -- cars an earlier photo test left on this road: away
			local q = X.CANDIDATES[st.fc0 % #X.CANDIDATES + 1]
			st.fc0 += 1
			local ok, v = Icons.closest_vehicle(px, py, pz, 25.0, q[2], 2)
			if ok and valid(v) and v ~= player_vehicle() then
				dbg("photo: put away a " .. q[1])
				X.put_away(v)
			end
		elseif st.fvh == nil then
			st.fvh = get_vehicle("photo" .. i, c[2], px, py, pz, math.deg(yaw) + 125.0)
			if st.fvh ~= nil then
				pcall(N, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", st.fvh, c[3])
				Icons.on_wheels(st.fvh, px, py, pz, yaw + math.rad(125.0))
				pcall(N, "VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", st.fvh, true)
				Icons.siren(st.fvh)
				st.t, st.fv = 4.0, 0
			elseif st.t > 40.0 then
				st_log(false, c[1] .. ": could not be made")
				st.step, st.t = st.step + 1, 0.0
			end
		elseif st.t > 6.0 and st.fv == 0 then
			st.fv = 1
			local _, seats = N("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", st.fvh)
			st_log(nil, string.format("%s: siren on %s, passengers %s, height %.2f", c[1], tostring(ask("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", st.fvh)), tostring(seats), Icons.height(st.fvh) or -1))
			dbg("SELFTEST SNAP car_" .. c[1])
		elseif st.t > 8.0 then
			X.put_away(st.fvh)
			st.fvh = nil
			st.step, st.t, st.fv = st.step + 1, 0.0, 0
		end
	end

	-- The "blocks" test: prep zone, pink wall, road block, spike trap. The camera can't be turned, so you
	-- are put where it already looks at the thing.
	function X.box(x: number, y: number, z: number, r: number): { Spot }
		return { { x = x - r, y = y - r, z = z }, { x = x + r, y = y - r, z = z }, { x = x + r, y = y + r, z = z }, { x = x - r, y = y + r, z = z } }
	end
	function X.blocks_test(st: any)
		local tt = X.tt
		if st.step == 100 and tt.f1 == nil then
			tt.f1, tt.f2 = marks.floor1, marks.floor2
			tt.off = X.wallOff
			X.wallOff = false
		end
		local me = player_ped()
		local x, y, z = coords(me)
		local _, _, _, yaw = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
		local fx, fy = -math.sin(yaw), math.cos(yaw)
		local mx, my = (tt.x0 + tt.x1) / 2, (tt.y0 + tt.y1) / 2
		-- the side of the prep zone the camera looks at from outside
		local best, wx, wy, nx, ny = math.huge, 0.0, 0.0, 0.0, 0.0
		for _, q in { { tt.x0, my, -1, 0 }, { tt.x1, my, 1, 0 }, { mx, tt.y0, 0, -1 }, { mx, tt.y1, 0, 1 } } do
			local dot = q[3] * fx + q[4] * fy
			if dot < best then
				best, wx, wy, nx, ny = dot, q[1], q[2], q[3], q[4]
			end
		end
		if st.step == 100 then
			if S.state == "active" then
				local bad = 0
				for _, b in S.bots do
					if bot_role(b) == "raider" and in_outline(b.spawn.x, b.spawn.y, 0.0, marks.prepzone) then
						bad += 1
					end
				end
				st_log(bad == 0, string.format("raider spawns inside the prep zone: %d", bad))
				st_teleport(wx - nx * 5.0, wy - ny * 5.0, tt.z)
				local g = st_bot_of("guard")
				st.bot = if g ~= nil then g.handle else nil
				st.step, st.t = 101, 0.0
			elseif st.t > 90.0 then
				st_log(false, "round never went live")
				st.step, st.t = 109, 0.0
			end
		elseif st.step == 101 and st.t > 2.5 then
			st_log(x ~= nil and not in_outline(x, y, 0.0, marks.prepzone), string.format("prep: raider (you) kept out of the prep zone (now %.0f,%.0f)", x or 0, y or 0))
			if st.bot ~= nil then
				set_ped_pos(st.bot, wx - nx * 4.0, wy - ny * 4.0, tt.z)
			end
			st_teleport(wx + nx * 9.0, wy + ny * 9.0, tt.z)
			st.step, st.t = 102, 0.0
		elseif st.step == 102 and st.t > 3.0 then
			local gx, gy = coords(st.bot or "")
			st_log(gx ~= nil and in_outline(gx, gy, 0.5, marks.prepzone) and not in_outline(gx, gy), string.format("prep: a guard may stand in the prep zone outside the building (at %.0f,%.0f)", gx or 0, gy or 0))
			-- our projection against the game's own, for points along the wall
			local n: number, worst: number = 0, 0.0
			if X.read_cam() then
				local c = X.cam :: { [string]: number }
				for k = -4, 4 do
					for _, up in { -0.5, 1.0, 2.5 } do
						local qx, qy, qz = wx - ny * k, wy + nx * k, tt.z + up
						local sx, sy = X.game_project(qx, qy, qz)
						local vx, vy, vd = X.view(qx, qy, qz)
						if sx ~= nil and vd > 0.3 then
							n += 1
							worst = math.max(worst, math.abs(0.5 + vx / vd * c.kx - sx), math.abs(0.5 - vy / vd * c.ky - sy))
						end
					end
				end
			end
			st_log(n > 5 and worst < 0.01, string.format("the pink wall is drawn where the game sees it: %d points, at most %.2f%% of the screen off", n, worst * 100))
			st_log(X.wallKind == "prepzone" and #X.wall > 0, string.format("pink wall during prep: %s, %d pieces in view", X.wallKind, #X.wall))
			dbg("SELFTEST SNAP wallprep")
			st.step, st.t = 103, 0.0
		elseif st.step == 103 and st.t > 2.0 then
			S.setupLeft = math.min(S.setupLeft, 0.05)
			st.step, st.t = 104, 0.0
		elseif st.step == 104 and st.t > 2.0 then
			local gx, gy = coords(st.bot or "")
			st_log(gx ~= nil and in_outline(gx, gy), string.format("prep over: the guard is back inside the building (at %.0f,%.0f)", gx or 0, gy or 0))
			st_log(X.wallKind == "building", "prep over: the pink wall is the building's now (" .. X.wallKind .. ")")
			-- 7 m outside the building, looking at it
			local bx, by = wx, wy
			for _ = 1, 60 do
				if in_outline(bx - nx, by - ny) then
					break
				end
				bx, by = bx - nx, by - ny
			end
			st_teleport(bx + nx * 6.0, by + ny * 6.0, tt.z)
			st.step, st.t = 105, 0.0
		elseif st.step == 105 and st.t > 2.0 then
			if st.takes == 0 then
				st.takes = -1
				dbg("SELFTEST SNAP wallbuilding")
			end
			if st.t > 3.5 and st.takes == -1 then
				st.takes = -2
				-- zone 1: 6 x 6 m around the guard, on their floor; zone 2: in front of you, outside
				local gx, gy, gz = coords(st.bot or "")
				if gx ~= nil then
					tt.g = { x = gx, y = gy, z = gz }
					marks.floor1 = X.box(gx, gy, gz, 3.0)
				end
				tt.p = { x = x - fx * 0.5, y = y - fy * 0.5, z = z }
				marks.floor2 = X.box(tt.p.x, tt.p.y, z, 1.5)
			end
			if st.t > 6.0 and st.takes == -2 then
				st.takes = -3
				local g = tt.g
				local gx, gy, gz = coords(st.bot or "")
				st_log(g ~= nil and gx ~= nil and X.floor_hit(gx, gy, gz) == nil and in_outline(gx, gy), string.format("closed floor zone: the guard was put out of it, still in the building (%.1f m away)", if g ~= nil and gx ~= nil then dist2d(g.x, g.y, gx, gy) else -1))
				st_log(g ~= nil and X.floor_hit(g.x, g.y, g.z) == "floor1" and X.floor_hit(g.x, g.y, g.z + 3.2) == nil and X.floor_hit(g.x, g.y, g.z - 3.2) == nil, "closed floor zone: that floor only, open above and below")
				st_log(X.floor_hit(x, y, z) == nil and dist2d(x, y, tt.p.x, tt.p.y) < 6.0, string.format("closed floor zone: you were put out of it (%.1f m away)", dist2d(x, y, tt.p.x, tt.p.y)))
				marks.floor2 = X.box(x + fx * 4.0, y + fy * 4.0, z, 1.5)
			end
			if st.t > 7.5 and st.takes == -3 then
				st.takes = -4
				tt.seen = #X.wall
				dbg("SELFTEST SNAP floorzone")
			end
			if st.t > 10.0 and st.takes == -4 then
				st.takes = -5
				X.wall_toggle()
			end
			if st.t > 11.0 then
				st_log(tt.seen > 0 and #X.wall == 0, string.format("pink wall key: %d pieces shown, %d when hidden", tt.seen, #X.wall))
				X.wall_toggle()
				st_log(not X.wallOff, "pink wall key: shown again")
				marks.floor1, marks.floor2 = tt.f1, tt.f2
				st.takes = 0
				st_log(not X.wallFault, "the pink wall ran without an error")
				local p = marks.roadblock[1]
				st_teleport(p.x - fx * 9.0, p.y - fy * 9.0, p.z + 0.5)
				st.step, st.t = 106, 0.0
			end
		elseif st.step == 106 and st.t > 8.0 then
			local a, b = X.block.cars.roadblock1a, X.block.cars.roadblock1b
			local ok = a ~= nil and b ~= nil and valid(a) and valid(b)
			st_log(ok, "road block: two police cars")
			if ok then
				local ax, ay = coords(a)
				local bx, by = coords(b)
				local _, ha = N("ENTITY::GET_ENTITY_HEADING", "h->f32", a)
				local _, hb = N("ENTITY::GET_ENTITY_HEADING", "h->f32", b)
				local gap = dist2d(ax, ay, bx, by)
				local toB = math.atan2(-(bx - ax), by - ay)
				local function off(h: number, want: number): number
					return math.abs((h - want + math.pi) % (2 * math.pi) - math.pi)
				end
				st_log(gap > 5.0 and gap < 8.0 and off(ha, toB) < 0.3 and off(hb, toB + math.pi) < 0.3,
					string.format("road block: cars face each other (%.1f m apart, %.0f and %.0f deg off)", gap, math.deg(off(ha, toB)), math.deg(off(hb, toB + math.pi))))
				local ua, ub = Icons.height(a), Icons.height(b)
				st_log(ua ~= nil and ub ~= nil and ua < 1.0 and ub < 1.0, string.format("road block: cars on the ground (%.2f and %.2f m)", ua or -1, ub or -1))
				st_log(nil, string.format("road block: lights on %s, sound %s", tostring(ask("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", a)), tostring(ask("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", a))))
			end
			dbg("SELFTEST SNAP roadblock")
			st.step, st.t = 107, 0.0
		elseif st.step == 107 and st.t > 2.0 then
			local p = marks.spikes[1]
			if st.takes == 0 then
				st.takes = 1
				st_teleport(p.x - fx * 8.0, p.y - fy * 8.0, p.z + 0.5)
			elseif st.t > 10.0 then
				local s1 = X.block.strips[1]
				local c = X.block.cars.spikes1
				st_log(s1 ~= nil and #s1.hs == X.PIECES, string.format("spike trap: %d of %d strips on the road", if s1 ~= nil then #s1.hs else 0, X.PIECES))
				local cx, cy = coords(c or "")
				st_log(cx ~= nil and dist2d(cx, cy, p.x, p.y) < 8.0, string.format("spike trap: a police car beside it (%.1f m)", if cx ~= nil then dist2d(cx, cy, p.x, p.y) else -1))
				dbg("SELFTEST SNAP spikes")
				st.step, st.t = 108, 0.0
			end
		elseif st.step == 108 and st.t > 2.0 then
			local p = marks.spikes[1]
			local v = S.raiderCars[1]
			if st.takes == 1 then
				st.takes = 2
				if v ~= nil and valid(v) then
					Icons.on_wheels(v, p.x, p.y, p.z, p.h or 0.0)
				end
			elseif st.t > 4.0 then
				st_log(v ~= nil and ask("VEHICLE::IS_VEHICLE_TYRE_BURST", "h,i32,b->b", v, 0, false), "spike trap: a van on the strip has a burst tyre")
				dbg("SELFTEST SNAP spikesvan")
				st.step, st.t = 109, 0.0
			end
		elseif st.step == 109 and st.t > 2.0 then
			if tt.left == nil then
				tt.left = {}
				for _, s1 in X.block.strips do
					for _, h in s1.hs do
						table.insert(tt.left, h)
					end
				end
				stop_match(true)
				st.t = 0.0
				return
			end
			local n = 0
			for _, h in tt.left do
				n += if valid(h) then 1 else 0
			end
			st_log(next(X.block.cars) == nil and n == 0 and #tt.left > 0, string.format("road block and spike trap gone after the match (%d of %d strips left)", n, #tt.left))
			X.wallOff = tt.off == true
			pcall(vise.storage.set, "pink_wall_off", X.wallOff)
			marks.floor1, marks.floor2 = tt.f1, tt.f2
			marks.roadblock, marks.spikes, marks.prepzone, marks.building = tt.rb, tt.sp, tt.pz, tt.bd -- yours again (the test ones were never saved)
			st.step, st.t = 9, 0.0
		end
	end
end

return X
