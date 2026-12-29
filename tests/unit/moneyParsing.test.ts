import { describe, it, expect } from 'vitest'
import { parseRinggitToSen, senToInputValue } from '../../src/utils/money'

describe('parseRinggitToSen', () => {
    it.each([
        ['12.50', 1250],
        ['12.5', 1250],
        ['12', 1200],
        ['0', 0],
        ['0.05', 5],
        ['RM 1,200.50', 120050],
        ['rm7', 700],
        ['  45.50 ', 4550],
    ])('turns %s into %i sen', (input, sen) => {
        expect(parseRinggitToSen(input)).toBe(sen)
    })

    it('avoids floating-point rounding', () => {
        expect(parseRinggitToSen('19.99')).toBe(1999)
        expect(parseRinggitToSen('0.29')).toBe(29)
        expect(parseRinggitToSen('1.15')).toBe(115)
    })

    it.each(['', 'abc', '-5', '12.345', '1.2.3', '12,5x', '.5', '1e3'])('rejects %j', (input) => {
        expect(parseRinggitToSen(input)).toBeNull()
    })

    it('rejects amounts too large to store exactly', () => {
        expect(parseRinggitToSen('99999999999999999999')).toBeNull()
    })
})

describe('senToInputValue', () => {
    it('round-trips with the parser', () => {
        for (const sen of [0, 5, 100, 1250, 120050]) {
            expect(parseRinggitToSen(senToInputValue(sen))).toBe(sen)
        }
        expect(senToInputValue(4550)).toBe('45.50')
    })
})