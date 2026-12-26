# LangArena in Cypra: runs the benchmarks that a configuration file lists, in its order.
#
#   main [run.js [part of a name]]
import binarytrees, brainfuck_array, brainfuck_recursion, matmul, matmul_m, base64_encode, base64_decode, json_generate, json_parse_dom, json_parse_mapping, sieve,\
    text_raytracer, neural_net, game_of_life, sort, maze, fannkuchredux, mandelbrot, nbody, spectralnorm                                                              # arena1
import graph_path, cache_simulation, calculator_ast, calculator_interpreter, words, buffer_hash, bwt, huffman, arith, lzw, csv_parse, distance, log_parser, template    # arena2
from bench import run_benchmarks

run_benchmarks({
    # arena1
    **binarytrees.benchmarks(), **brainfuck_array.benchmarks(), **brainfuck_recursion.benchmarks(), **matmul.benchmarks(), **matmul_m.benchmarks(),
    **base64_encode.benchmarks(), **base64_decode.benchmarks(), **json_generate.benchmarks(), **json_parse_dom.benchmarks(), **json_parse_mapping.benchmarks(),
    **sieve.benchmarks(), **text_raytracer.benchmarks(), **neural_net.benchmarks(), **game_of_life.benchmarks(), **sort.benchmarks(), **maze.benchmarks(),
    **fannkuchredux.benchmarks(), **mandelbrot.benchmarks(), **nbody.benchmarks(), **spectralnorm.benchmarks(),
    # arena2
    **graph_path.benchmarks(), **cache_simulation.benchmarks(), **calculator_ast.benchmarks(), **calculator_interpreter.benchmarks(),
    **words.benchmarks(), **buffer_hash.benchmarks(), **bwt.benchmarks(), **huffman.benchmarks(), **arith.benchmarks(), **lzw.benchmarks(),
    **csv_parse.benchmarks(), **distance.benchmarks(), **log_parser.benchmarks(), **template.benchmarks(),
}, complete=True)
