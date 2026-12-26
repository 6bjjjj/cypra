fn main(){let n=700usize;let a:Vec<Vec<f64>>=(0..n).map(|i|(0..n).map(|j|(i*j%7) as f64).collect()).collect();let b:Vec<Vec<f64>>=(0..n).map(|i|(0..n).map(|j|(i+j) as f64).collect()).collect();
let mut c=vec![vec![0.0f64;n];n];for i in 0..n{for k in 0..n{let x=a[i][k];for j in 0..n{c[i][j]+=x*b[k][j];}}}let s:f64=(0..n).map(|i|c[i][i]).sum();println!("{:.1}",s);}
