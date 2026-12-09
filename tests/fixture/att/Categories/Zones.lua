-- A cut-down copy of the shape of AllTheThings' db/Camelot/Categories files, for tests.
local appName, _ = ...
_.AddEventHandler("OnBuildDataCache", function(categories)
local h,i,inst,m,n,o,q,r=_.CreateCustomHeader,_.CreateItem,_.CreateInstance,_.CreateMap,_.CreateNPC,_.CreateObject,_.CreateQuest,_.CreateRecipe;
categories.Zones=
h(-732,{mapID=947,g={
m(1415,{g={
m(1433,{g={
h(-58,{g={
n(256729,{coords={
[1433]={{10.8,72.6}}},r=2,g={
r(1250799,{b=1,cost={{"c",3402,180}},itemID=250386,learnedAt=275,minReputation={2586,9000}}),
r(1,{itemID=999999})}}),
n(340,{g={
r(2,{isLimited=1,itemID=5000})}})}}),
h(-63,{g={
r(17574,{crs={9262,9264,9265,9266},itemID=13494})}}),
h(-45,{g={
_.ResolveQuestData(q(38,{qgs={235},r=2,g={
r(2543,{itemID=728})}}))}})}})}})}});
categories.Instances=
inst(231,{coords={
[1433]={{24.3,39.8}}},g={
o(500,{cost={{"i",9280,1}},g={
r(3952,{itemID=14639})}}),
n(7800,{g={
r(3953,{itemID=14640})}})}});
categories.Professions=
h(-44,{g={
r(2330,{learnedAt=55,requireSkill=171}),
r(2330,{learnedAt=60,requireSkill=171}),
r(2331,{requireSkill=171})}});
categories.ExpansionFeatures=
h(-1000,{g={
q(94213,{coords={
[1433]={{60.2,72.4}}},cost={{"i",3385,1}},crs={257315},qss={264013}}),
q(94320,{coords={
[1433]={{50.8,11.6}}},cost={{"i",9088,1}},crs={11706},lvl=35,qss={264120}}),
q(94237,{cost={{"i",15997,200}},crs={262001},lvl=20,qss={264037}}),
q(77,{cost={{"i",2406,3}},qss={5555}})}});
categories.WorldDrops=
h(-698,{g={
i(2406),
r(5,{itemID=7000,u=2})}});
end)
