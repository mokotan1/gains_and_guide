import assert from "node:assert/strict";
import test from "node:test";
import {valid,off,usda} from "./product.ts";

test("validates check digits",()=>{
  for(const c of ["96385074","016000275287","00016000275287","3017620422003"]) assert.ok(valid(c));
  for(const c of ["123","12345678","00000000","3017620422001"]) assert.ok(!valid(c));
});

test("OFF handles mg, ml, zero, missing values, and kJ",()=>{
  const code="3017620422003";
  const row={code,product_name_ko:"예시",quantity:"1 L",nutriments:{
    "energy-kj_100g":418.4, "sodium_100g":0.45, "sugars_100g":0,"fat_100g":null,
  }};
  const found=off(row,code);
  assert.ok(Math.abs(found.kcal-100)<0.001);
  assert.equal(found.unit,"ml");
  assert.deepEqual(found.nutrients,{na:450,su:0});
  assert.equal(off(row,"96385074"),null);
  assert.equal(off({...row,nutriments:{}},code),null);
});

test("USDA requires exact GTIN including check digit and matching nutrient units",()=>{
  const row = {gtinUpc:"00016000275287",description:"Cheerios",servingSizeUnit:"GRM",
    foodNutrients:[
      {nutrientId:1008,unitName:"KCAL",value:374},
      {nutrientId:1093,unitName:"MG",value:22},
      {nutrientId:1003,unitName:"G",value:0},
      {nutrientId:1004,unitName:"MG",value:3000},
    ]};
  assert.equal(usda([row],"3017620422003"),null);
  const found = usda([row],"016000275287");
  assert.deepEqual(found.nutrients,{na:22,p:0});
  assert.equal(found.kcal,374);
  assert.equal(found.unit,"g");
});
