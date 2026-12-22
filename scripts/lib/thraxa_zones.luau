--!strict
-- Project THRAXA, second file: road blocks, spike traps, the guards' prep zone and the pink zone wall.
-- Lives in scripts/lib/ and is loaded by project_thraxa.luau (VISE takes scripts of 256 KB at most, and
-- the main file is close to that). init() is handed what it needs from the main file.
type Spot = { x: number, y: number, z: number, h: number? }
local X: any = {
	block = { cars = {}, done = {}, strips = {}, lockAt = {}, locked = {} }, -- this round's road block and spike trap cars and strips
	prepWarned = false,
	STRIP = "",
	OUTLINE = { building = true, prepzone = true, floor1 = true, floor2 = true, floor3 = true }, -- marks that are corners of an outline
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

function X.init(T: any)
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

	-- The prep zone: an outline of its own (marked like the building). During the 30 s prep guards may
	-- go anywhere in it and raiders are kept out of it; then it is gone and guards are locked in the building.
	function X.in_prep(x: number, y: number, z: number, margin: number?): boolean
		local poly = marks.prepzone
		if S.setupLeft <= 0 or #poly < 3 or not in_outline(x, y, margin, poly) then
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

	-- Called for every living player and bot: true when they stood in a closed zone and were moved out.
	function X.floor_gate(b: any, h: string, x: number, y: number, z: number): boolean
		if X.floor_hit(x, y, z) == nil then
			if b.fzT == nil or S.clock - b.fzT > 0.3 or S.clock < b.fzT then
				b.fzT, b.fzA, b.fzB = S.clock, b.fzB, { x = x, y = y, z = z }
			end
			return false
		end
		local p = b.fzA or b.fzB
		if p ~= nil and dist2d(p.x, p.y, x, y) < 12.0 and math.abs(p.z - z) < 6.0 and X.floor_hit(p.x, p.y, p.z) == nil then
			set_ped_pos(h, p.x, p.y, p.z)
		else
			local ox, oy = X.step_out(x, y, z)
			set_ped_pos(h, ox, oy, z)
		end
		pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
		if b.isPlayer and S.clock - (X.floorSaid or -10.0) > 4.0 then
			X.floorSaid = S.clock
			pcall(vise.subtitle.show, "Closed area on this floor", 2500)
		end
		return true
	end

	function X.floor_counts(): string
		return string.format("floor zone corners %d/%d/%d", #marks.floor1, #marks.floor2, #marks.floor3)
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
	X.wall = {} :: { { p: { number }, a: number } } -- corners x1, y1, x2, y2 ... (0..1 of the screen) and strength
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
				local prep = #marks.prepzone >= 3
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
			X.wall_pieces(poly, reach, px, py, if flat then 2.6 else X.WALL_H, flat)
		end
		if S.active and S.state == "active" then -- the closed zones of the floor you are on
			for _, f in FLOORS do
				local fp = marks[f]
				if #fp >= 3 and math.abs(pz - level(fp)) < 2.0 then
					X.wall_pieces(fp, 25.0, px, py, 2.6, true)
				end
			end
		end
	end

	-- flat: stands on the marked height (a floor inside a building), not on the ground below it.
	function X.wall_pieces(poly: { Spot }, reach: number, px: number, py: number, tall: number, flat: boolean)
		local cam = X.cam :: { [string]: number }
		local n = #poly
		for i = 1, if n >= 3 then n else 1 do
			local a, b = poly[i], poly[(i % n) + 1]
			local len = dist2d(a.x, a.y, b.x, b.y)
			local parts = math.clamp(math.ceil(len / 3.0), 1, 60)
			for k = 0, (if len < 0.3 then 0 else parts) - 1 do
				local t0, t1 = k / parts, (k + 1) / parts
				local x0, y0, z0 = a.x + (b.x - a.x) * t0, a.y + (b.y - a.y) * t0, a.z + (b.z - a.z) * t0 - 1.1
				local x1, y1, z1 = a.x + (b.x - a.x) * t1, a.y + (b.y - a.y) * t1, a.z + (b.z - a.z) * t1 - 1.1
				local d = dist2d(px, py, (x0 + x1) / 2, (y0 + y1) / 2)
				if d < reach and #X.wall < 160 then
					-- the piece's 4 corners as the camera sees them, cut off 0.3 m in front of it
					local c4 = { { x0, y0, if flat then z0 else X.foot(x0, y0, z0) }, { x1, y1, if flat then z1 else X.foot(x1, y1, z1) }, { x1, y1, z1 + tall }, { x0, y0, z0 + tall } }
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
						table.insert(X.wall, { p = out, a = math.clamp((reach - d) / (reach * 0.4), 0.0, 1.0) })
					end
				end
			end
		end
	end

	-- Fills each piece with upright strips (the overlay only has straight boxes), brighter at the foot.
	function X.wall_draw()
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
					if not vise.ui.draw_rect_gradient(s * STEP, top, STEP, foot - top, 1.0, 0.25, 0.7, 0.10 * q.a, 1.0, 0.25, 0.7, 0.42 * q.a, 1) then
						vise.ui.draw_rect(s * STEP, top, STEP, foot - top, 1.0, 0.25, 0.7, 0.25 * q.a)
					end
				end
			end
		end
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
		for i, p in marks.roadblock do
			local hd = p.h or 0.0
			local rx, ry = math.cos(hd), math.sin(hd) -- across the road
			if i > CFG.ROADBLOCKS or not X.block_car("roadblock" .. i .. "a", p.x - rx * 3.1, p.y - ry * 3.1, p.z - 1.0, hd - math.pi / 2, X.SUV)
				or not X.block_car("roadblock" .. i .. "b", p.x + rx * 3.1, p.y + ry * 3.1, p.z - 1.0, hd + math.pi / 2, X.SUV) then
				break
			end
		end
		if #marks.spikes == 0 or X.STRIP == "" then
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
		for i, p in marks.spikes do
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
		building = "Marking the building: hold Y and shoot a corner, aim + 9, or put a waypoint on the map (each = the next corner). - takes back the last",
		prepzone = "Marking the PREP ZONE (where guards may go during the 30 s prep): corners one after another, as for the building (aim + 9, hold Y and shoot, or a map waypoint)",
		floor1 = "Marking CLOSED FLOOR ZONE 1: stand on that floor and mark corners (aim + 9, or hold Y and shoot). Nobody may enter it on this floor; other floors stay open",
		floor2 = "Marking CLOSED FLOOR ZONE 2: stand on that floor and mark corners (aim + 9, or hold Y and shoot)",
		floor3 = "Marking CLOSED FLOOR ZONE 3: stand on that floor and mark corners (aim + 9, or hold Y and shoot)",
		roadblock = "Marking a ROAD BLOCK: stand in the middle of the road, face along it, press 9 (two police SUVs nose to nose across it)",
		spikes = "Marking a SPIKE TRAP: stand in the middle of the road, face along it, press 9 (a spike strip across it, a police car beside it)",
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
	X.tt = {} :: { [string]: any }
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
			marks.roadblock, marks.spikes, marks.prepzone = tt.rb, tt.sp, tt.pz -- yours again (the test ones were never saved)
			st.step, st.t = 9, 0.0
		end
	end
end

return X
