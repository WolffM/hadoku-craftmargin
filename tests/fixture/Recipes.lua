-- Hand-made data for tests/test_addon.lua; every expected number there is worked out from this.
CraftMargin_Recipes = {
generated = 1,
professions = { ["alchemy"] = "Alchemy", ["tailoring"] = "Tailoring" },
recipes = {
  {"Potion P","alchemy",102,1,{{100,2},{3371,1}},9001,nil,60,90,nil},
  {"Oil O","alchemy",103,2,{{100,1}},9002,nil,60,90,nil},
  {"Elixir E","alchemy",104,1,{{103,2},{3371,1}},9003,150,170,190,{556,555}},
  {"Batch B","alchemy",105,5,{{100,1}},9004,nil,60,90,nil},
  {"Mystery M","alchemy",107,1,{{106,1}},9005,nil,60,90,nil},
  {"Rare R","alchemy",109,1,{{100,1}},9006,nil,60,90,nil},
  {"Cloth C","tailoring",108,1,{{103,1}},9007,nil,60,90,nil},
},
items = {
  [100]={"Herb A",1,7,9},
  [102]={"Potion P",1,0,1},
  [103]={"Oil O",1,7,11},
  [104]={"Elixir E",2,0,2},
  [105]={"Batch B",1,0,5},
  [108]={"Cloth C",3,4,1},
  [3371]={"Empty Vial",1,7,11},
  [555]={"Recipe: Elixir E",2,9,6},
},
suffixes = {
  [501]="of the Boar",
  [502]="of the Bear",
},
}
