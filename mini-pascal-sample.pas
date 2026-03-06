program demo;
var x, y, z, q, w, t;
begin
  x := 5;
  y := 1;
  z := 0;
  q := 0;
  while x > 0 do
  begin
    if x <> 3 then
      z := z + (x * 2)
    else
      z := z + (-1);
    q := (z / 1);
    y := y * x;
    x := x - 1
  end;
  if y = 120 then
    w := 1
  else
    w := 0;
  if z < q then
    t := 111
  else
    t := 222;
  if w <= 1 then
    w := w + 10
  else
    w := w + 20;
  if y >= 120 then
    t := t + 1
  else
    t := t + 2;
  write(y);
  writeln;
  write(z);
  writeln;
  write(w);
  writeln;
  write(t);
  writeln
end.
